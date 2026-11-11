import AwaazCore
import CryptoKit
import Foundation
import GRDB
import os

/// The encrypted history: a SQLCipher database plus sealed audio files under one directory.
///
/// Layout: `<directory>/awaaz.sqlite` and `<directory>/takes/<uuid>.m4a.enc`. The database key
/// and the file key are both derived from the custody's DataKey. Every method runs
/// synchronously on the caller's thread; the app calls it from a background task.
public final class TakeStore: Sendable {
    static let databaseName = "awaaz.sqlite"
    static let takesDirectoryName = "takes"

    /// The store's root directory.
    public let directory: URL
    let queue: DatabaseQueue
    private let fileKey: SymmetricKey

    /// Opens or creates the store in `directory` with the key `custody` provides and migrates
    /// the schema to the current version.
    public init(directory: URL, custody: some KeyCustody) throws {
        self.directory = directory
        let key = try custody.loadOrCreate()
        fileKey = key.fileKey
        for folder in [directory, directory.appending(path: Self.takesDirectoryName)] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        let path = directory.appending(path: Self.databaseName).path(percentEncoded: false)
        do {
            queue = try DatabaseQueue(path: path, configuration: Self.configuration(key: key))
            try Migrations.migrator.migrate(queue)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            throw TakeStoreError.unreadableDatabase(path: path)
        }
        // Every open puts the folder back to owner only, the database it just made included.
        FolderLock.apply(to: directory)
        Log.store.info("Opened the store at \(path)")
    }

    /// Seals `audio` into takes/ and inserts the row in one transaction: a failed insert never
    /// leaves a sealed file behind, and a failed file write rolls the row back.
    public func save(_ take: TakeRecord, audio: URL?) throws {
        try save(take, audioData: try audio.map { try Data(contentsOf: $0) })
    }

    /// `save(_:audio:)` with the m4a already in memory, sealed from there so no plaintext copy
    /// ever touches the disk.
    public func save(_ take: TakeRecord, audioData: Data?) throws {
        var stored = take
        var sealed: (url: URL, data: Data)?
        if let audioData {
            let relative = Self.audioPath(for: take.id)
            let url = directory.appending(path: relative)
            sealed = (url, SealedFile.seal(audioData, key: fileKey))
            stored.audioPath = relative
        }
        let row = try TakeRow(stored, createdAt: .now)
        try queue.write { db in
            try row.insert(db)
            if let sealed {
                try sealed.data.write(to: sealed.url, options: .atomic)
                // The folder is owner only already; the next open would tighten a miss.
                try? FileManager.default.setAttributes(
                    [.posixPermissions: Int(FolderLock.fileMode)],
                    ofItemAtPath: sealed.url.path(percentEncoded: false))
            }
        }
        Log.store.info("Saved take \(take.id.uuidString, privacy: .public)")
    }

    /// The newest `limit` takes, or with `before` the newest that started before that date.
    public func takes(limit: Int, before: Date? = nil) throws -> [TakeRecord] {
        try queue.read { db in
            var request =
                TakeRow
                .order(TakeRow.Columns.startedAt.desc, TakeRow.Columns.createdAt.desc)
                .limit(limit)
            if let before {
                request = request.filter(
                    TakeRow.Columns.startedAt < before.timeIntervalSinceReferenceDate)
            }
            return try request.fetchAll(db).map { try $0.record() }
        }
    }

    /// Every take that started at `since` or later, newest first.
    public func takes(since: Date) throws -> [TakeRecord] {
        try queue.read { db in
            try TakeRow
                .filter(TakeRow.Columns.startedAt >= since.timeIntervalSinceReferenceDate)
                .order(TakeRow.Columns.startedAt.desc, TakeRow.Columns.createdAt.desc)
                .fetchAll(db).map { try $0.record() }
        }
    }

    /// The newest `limit` takes that started before `before` and hold `query` in their final
    /// text, their raw transcript or their app's name, newest first. ASCII letters match in
    /// either case; `%` and `_` in the query stand for themselves.
    public func takes(matching query: String, limit: Int, before: Date) throws -> [TakeRecord] {
        let escaped = query.replacing("\\", with: "\\\\").replacing("%", with: "\\%")
            .replacing("_", with: "\\_")
        let pattern = "%\(escaped)%"
        return try queue.read { db in
            try TakeRow.fetchAll(
                db,
                sql: """
                    SELECT * FROM takes
                    WHERE startedAt < ?
                      AND (finalText LIKE ? ESCAPE '\\' OR rawText LIKE ? ESCAPE '\\'
                           OR appName LIKE ? ESCAPE '\\')
                    ORDER BY startedAt DESC, createdAt DESC LIMIT ?
                    """,
                arguments: [
                    before.timeIntervalSinceReferenceDate, pattern, pattern, pattern, limit,
                ]
            ).map { try $0.record() }
        }
    }

    /// One take by id, or nil.
    public func take(id: UUID) throws -> TakeRecord? {
        try row(for: id)?.record()
    }

    /// Replaces one take's final text, as a fix in the take's detail does. The raw transcript,
    /// the audio and everything else stay as they were; an unknown id throws `notFound`.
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

    /// Records a paste of one take made after it was stored, as Paste again on the Takes page
    /// does for a take that did not land, and a carried take dropped by a click, which also
    /// says so in `landing`. Everything else stays as it was. An unknown id throws `notFound`.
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

    /// Removes the row, what fixes to it did, the fixes to it not yet enough to learn from, and
    /// its sealed audio; an unknown id is not an error.
    public func delete(id: UUID) throws {
        let audioPath = try queue.write { db -> String? in
            try db.execute(
                sql: "DELETE FROM fix_outcomes WHERE takeID = ?", arguments: [id.uuidString])
            // A pending fix holds the take's heard and written words.
            try db.execute(
                sql: "DELETE FROM pending_fixes WHERE takeID = ?", arguments: [id.uuidString])
            guard let row = try TakeRow.fetchOne(db, key: id.uuidString) else {
                return nil
            }
            try row.delete(db)
            return row.audioPath
        }
        if let audioPath {
            try removeIfPresent(directory.appending(path: audioPath))
        }
        Log.store.info("Deleted take \(id.uuidString, privacy: .public)")
    }

    /// The decrypted audio of one take, an m4a.
    public func audio(for id: UUID) throws -> Data {
        guard let row = try row(for: id) else {
            throw TakeStoreError.notFound(id)
        }
        guard let audioPath = row.audioPath else {
            throw TakeStoreError.noAudio(id)
        }
        let sealed = try Data(contentsOf: directory.appending(path: audioPath))
        return try SealedFile.open(sealed, key: fileKey)
    }

    /// Opens every connection with the database key derived from `key`.
    static func configuration(key: DataKey) -> Configuration {
        let hex = key.databaseKey.hexString
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA key = \"x'\(hex)'\"")
        }
        return configuration
    }

    /// Where a take's sealed audio lives, relative to the store directory.
    static func audioPath(for id: UUID) -> String {
        "\(takesDirectoryName)/\(id.uuidString).m4a.enc"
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
