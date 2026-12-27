import AwaazCore
import CryptoKit
import Foundation
import GRDB
import Synchronization
import os

// ADR 0007 D100
/// The encrypted history: a SQLCipher database plus sealed audio files under one directory.
public final class TakeStore: Sendable {
    static let databaseName = "awaaz.sqlite"
    static let takesDirectoryName = "takes"

    /// The store's root directory.
    public let directory: URL
    let queue: StoreQueue
    let sweepsAudio: Bool
    private let fileKey: SymmetricKey
    // ADR 0016 D28
    let liveReadings = Mutex<[UUID: Int]>([:])

    /// Opens or creates the store in `directory` with the key `custody` provides and migrates the schema to the current version; `sweepsAudio` false, for a store opened beside the app, leaves unclaimed audio to the app's store.
    public init(directory: URL, custody: some KeyCustody, sweepsAudio: Bool = true) throws {
        self.directory = directory
        self.sweepsAudio = sweepsAudio
        let key = try custody.loadOrCreate()
        fileKey = key.fileKey
        for folder in [directory, directory.appending(path: Self.takesDirectoryName)] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        let path = directory.appending(path: Self.databaseName).path(percentEncoded: false)
        do {
            let database = try DatabaseQueue(
                path: path, configuration: Self.configuration(key: key))
            try Migrations.migrator.migrate(database)
            queue = StoreQueue(database)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            throw TakeStoreError.unreadableDatabase(path: path)
        }
        // ADR 0007 D65
        FolderLock.apply(to: directory)
        try removeUnclaimedAudio()
        Log.store.info("Opened the store at \(path)")
    }

    // ADR 0012 D73
    /// Closes the database once the access in flight ends; every later access throws `TakeStoreError.closed` before it reaches the database.
    public func close() throws {
        try queue.close()
        Log.store.info("Closed the store")
    }

    // ADR 0012 D75
    /// Runs `access` on a Dispatch queue, never on a thread of the Swift concurrency pool, so a wait for the access in flight holds no thread of the pool.
    public func onQueue<Value: Sendable>(
        _ access: @escaping @Sendable (TakeStore) throws -> Value
    ) async throws -> Value {
        try await Blocking.run(on: .global(qos: .userInitiated)) { try access(self) }
    }

    /// Seals `audio` into takes/ and inserts the row in one transaction: a failed insert or file write leaves neither behind.
    public func save(_ take: TakeRecord, audio: URL?) throws {
        try save(take, audioData: try audio.map { try Data(contentsOf: $0) })
    }

    /// `save(_:audio:)` with the m4a already in memory, sealed from there so no plaintext copy ever touches the disk.
    public func save(_ take: TakeRecord, audioData: Data?) throws {
        try restore([(take, audioData)])
        Log.store.info("Saved take \(take.id.uuidString, privacy: .public)")
    }

    // ADR 0007 D125
    /// Saves `takes` as `save(_:audioData:)` does, in their order and with what the fixes to them did, all in one transaction: a failure leaves none of them behind.
    public func restore(
        _ takes: [(record: TakeRecord, audio: Data?)], outcomes: [FixOutcome] = [],
        pendingFixes: [PendingFix] = []
    ) throws {
        let entries = try takes.map { take in
            var stored = take.record
            var sealed: (url: URL, data: Data)?
            if let audio = take.audio {
                let relative = Self.audioPath(for: take.record.id)
                let url = directory.appending(path: relative)
                sealed = (url, SealedFile.seal(audio, key: fileKey))
                stored.audioPath = relative
            }
            return (row: try TakeRow(stored, createdAt: .now), sealed: sealed)
        }
        // ADR 0007 D101
        var begun: [URL] = []
        do {
            try queue.write { db in
                for entry in entries {
                    try entry.row.insert(db)
                    if let sealed = entry.sealed {
                        begun.append(sealed.url)
                        try removeIfPresent(sealed.url)
                        try Self.writeOwnerOnly(sealed.data, to: sealed.url)
                    }
                }
                for outcome in outcomes { try Self.insert(outcome, db) }
                for fix in pendingFixes { try Self.insert(fix, db) }
            }
        } catch {
            for url in begun {
                do {
                    try removeIfPresent(url)
                } catch {
                    Log.store.error(
                        "sealed audio of a failed save not removed: \(error)")
                }
            }
            throw error
        }
    }

    // ADR 0007 D108
    /// Whether the store has takes, meetings, pending fixes or sealed audio left to delete.
    public func hasHistory() throws -> Bool {
        try queue.read { db in
            let hasRows = try Bool.fetchOne(
                db,
                sql: """
                    SELECT EXISTS (SELECT 1 FROM takes)
                        OR EXISTS (SELECT 1 FROM meetings)
                        OR EXISTS (SELECT 1 FROM pending_fixes)
                    """)
            if hasRows == true { return true }
            guard let files = try? sealedAudioFiles() else { return true }
            return !files.isEmpty
        }
    }

    /// The newest `limit` takes, or with `before` the newest that started before that date, their words left unread: `words` is nil whether or not the take has any; read one take with `take(id:)` before saving or exporting it.
    public func takes(limit: Int, before: Date? = nil) throws -> [TakeRecord] {
        try queue.read { db in
            var request =
                TakeRow.listed
                .order(TakeRow.Columns.startedAt.desc, TakeRow.Columns.createdAt.desc)
                .limit(limit)
            if let before {
                request = request.filter(
                    TakeRow.Columns.startedAt < before.timeIntervalSinceReferenceDate)
            }
            return try request.fetchAll(db).map { try $0.record() }
        }
    }

    /// Every take that started at `since` or later, newest first, their words left unread: `words` is nil whether or not the take has any; read one take with `take(id:)` before saving or exporting it.
    public func takes(since: Date) throws -> [TakeRecord] {
        try queue.read { db in
            try TakeRow.listed
                .filter(TakeRow.Columns.startedAt >= since.timeIntervalSinceReferenceDate)
                .order(TakeRow.Columns.startedAt.desc, TakeRow.Columns.createdAt.desc)
                .fetchAll(db).map { try $0.record() }
        }
    }

    // ADR 0007 D99
    /// The newest `limit` takes that started before `before` and hold `query` in their final text, raw transcript or app name, newest first, their words left unread: `words` is nil whether or not the take has any; read one take with `take(id:)` before saving or exporting it.
    public func takes(matching query: String, limit: Int, before: Date) throws -> [TakeRecord] {
        let pattern = Self.likePattern(query)
        return try queue.read { db in
            try TakeRow.listed
                .filter(
                    sql: """
                        startedAt < ?
                          AND (finalText LIKE ? ESCAPE '\\' OR rawText LIKE ? ESCAPE '\\'
                               OR appName LIKE ? ESCAPE '\\')
                        """,
                    arguments: [before.timeIntervalSinceReferenceDate, pattern, pattern, pattern]
                )
                .order(TakeRow.Columns.startedAt.desc, TakeRow.Columns.createdAt.desc)
                .limit(limit)
                .fetchAll(db).map { try $0.record() }
        }
    }

    /// One take by id with its words, or nil.
    public func take(id: UUID) throws -> TakeRecord? {
        try row(for: id)?.record()
    }

    // ADR 0007 D125
    /// The takes `ids` with their words, in that order; an unknown id is left out.
    public func storedTakes(among ids: [UUID]) throws -> [TakeRecord] {
        try queue.read { db in
            try ids.compactMap { try TakeRow.fetchOne(db, key: $0.uuidString)?.record() }
        }
    }

    /// Replaces one take's final text, as a fix in the take's detail does; an unknown id throws `notFound`.
    public func update(id: UUID, finalText: String) throws {
        let changed = try queue.write { db -> Int in
            try db.execute(
                sql: "UPDATE takes SET finalText = ? WHERE id = ?",
                arguments: [finalText, id.uuidString])
            return db.changesCount
        }
        guard changed > 0 else { throw TakeStoreError.notFound(id) }
        Log.store.info("Updated the final text of take \(id.uuidString, privacy: .public)")
    }

    // ADR 0007 D98
    /// Records a paste of one take made after it was stored; an unknown id throws `notFound`.
    public func update(id: UUID, receipt: Receipt, landing: Landing? = nil) throws {
        let json = try TakeRow.json(receipt)
        let landingJSON = try landing.map(TakeRow.json)
        let changed = try queue.write { db -> Int in
            if let landingJSON {
                try db.execute(
                    sql: "UPDATE takes SET receipt = ?, landing = ? WHERE id = ?",
                    arguments: [json, landingJSON, id.uuidString])
            } else {
                try db.execute(
                    sql: "UPDATE takes SET receipt = ? WHERE id = ?",
                    arguments: [json, id.uuidString])
            }
            return db.changesCount
        }
        guard changed > 0 else { throw TakeStoreError.notFound(id) }
        Log.store.info("Recorded a paste of take \(id.uuidString, privacy: .public)")
    }

    /// Removes the row, its fix outcomes, its pending fixes and its sealed audio; an unknown id is not an error.
    public func delete(id: UUID) throws {
        if let failure = try delete(ids: [id]) { throw failure }
    }

    // ADR 0007 D125
    /// Removes the takes `ids` as `delete(id:)` does, all in one transaction, then their audio; returns the first error of a file that would not go, whose take is gone all the same.
    public func delete(ids: [UUID]) throws -> (any Error)? {
        let audioPaths = try queue.write { db in
            try ids.map(\.uuidString).compactMap { id in
                try db.execute(sql: "DELETE FROM fix_outcomes WHERE takeID = ?", arguments: [id])
                // ADR 0007 D66
                try db.execute(sql: "DELETE FROM pending_fixes WHERE takeID = ?", arguments: [id])
                let path = try String.fetchOne(
                    db, sql: "SELECT audioPath FROM takes WHERE id = ?", arguments: [id])
                try db.execute(sql: "DELETE FROM takes WHERE id = ?", arguments: [id])
                return path
            }
        }
        var failure: (any Error)?
        for path in audioPaths {
            do {
                try removeIfPresent(directory.appending(path: path))
            } catch {
                Log.store.error("sealed audio of a deleted take not removed: \(error)")
                failure = failure ?? error
            }
        }
        Log.store.info("Deleted \(ids.count) takes")
        return failure
    }

    // ADR 0007 D108
    /// Removes all takes with their fix outcomes, pending fixes and sealed audio.
    public func deleteAllTakes() throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM fix_outcomes WHERE takeID IN (SELECT id FROM takes)")
            try db.execute(sql: "DELETE FROM pending_fixes WHERE takeID IN (SELECT id FROM takes)")
            try db.execute(sql: "DELETE FROM takes")
        }
        if let failure = try sweepUnclaimedAudio().failure { throw failure }
    }

    /// The decrypted audio of one take, an m4a.
    public func audio(for id: UUID) throws -> Data {
        guard let take = try take(id: id) else {
            throw TakeStoreError.notFound(id)
        }
        guard let audio = try audio(of: take) else {
            throw TakeStoreError.noAudio(id)
        }
        return audio
    }

    // ADR 0007 D125
    /// The decrypted audio of a take already read, nil without any.
    public func audio(of take: TakeRecord) throws -> Data? {
        guard let audioPath = take.audioPath else { return nil }
        let sealed = try Data(contentsOf: directory.appending(path: audioPath))
        return try SealedFile.open(sealed, key: fileKey)
    }

    static func configuration(key: DataKey) -> Configuration {
        let hex = key.databaseKey.hexString
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA key = \"x'\(hex)'\"")
        }
        return configuration
    }

    // ADR 0007 D99
    static func likePattern(_ query: String) -> String {
        let escaped = query.replacing("\\", with: "\\\\").replacing("%", with: "\\%")
            .replacing("_", with: "\\_")
        return "%\(escaped)%"
    }

    static func audioPath(for id: UUID) -> String {
        "\(takesDirectoryName)/\(id.uuidString).m4a.enc"
    }

    // ADR 0007 D101
    static func writeOwnerOnly(_ data: Data, to url: URL) throws {
        let descriptor = open(
            url.path(percentEncoded: false), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC,
            FolderLock.fileMode)
        guard descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
    }

    private func row(for id: UUID) throws -> TakeRow? {
        try queue.read { db in try TakeRow.fetchOne(db, key: id.uuidString) }
    }

    func removeIfPresent(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return
        }
        try FileManager.default.removeItem(at: url)
    }
}
