import Foundation
import GRDB
import os

extension TakeStore {
    /// How many takes started before `date`, leaving out `kept`: what `deleteTakes(startedBefore:keeping:)` would remove now.
    public func countTakes(startedBefore date: Date, keeping kept: UUID? = nil) throws -> Int {
        try queue.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM takes WHERE startedAt < ? AND id IS NOT ?",
                arguments: [date.timeIntervalSinceReferenceDate, kept?.uuidString]) ?? 0
        }
    }

    // ADR 0007 D96
    /// Removes every take that started before `date` but `kept`, with its fix outcomes and sealed audio, and returns how many it removed.
    @discardableResult
    public func deleteTakes(startedBefore date: Date, keeping kept: UUID? = nil) throws -> Int {
        let cutoff = date.timeIntervalSinceReferenceDate
        var removed = 0
        while true {
            let gone = try deleteOldestTakes(startedBefore: cutoff, keeping: kept)
            guard !gone.isEmpty else { break }
            removed += gone.count
            try removeAudio(of: gone)
        }
        // ADR 0007 D72
        queue.waitForOthers()
        try queue.write { db in
            try db.execute(
                sql: """
                    DELETE FROM fix_outcomes
                    WHERE at < ? AND takeID NOT IN (SELECT id FROM takes)
                    """,
                arguments: [cutoff])
        }
        try removeUnclaimedAudio()
        if removed > 0 {
            Log.store.info("Deleted \(removed) takes past their keeping")
        }
        return removed
    }

    // ADR 0007 D124
    static let mostTakesPerHold = 50
    private static let longestStep: Duration = .milliseconds(4)

    private func deleteOldestTakes(
        startedBefore cutoff: Double, keeping kept: UUID?
    ) throws -> [(id: String, audio: String?)] {
        // ADR 0007 D124
        queue.waitForOthers()
        guard !queue.isClosing else { throw TakeStoreError.closed }
        return try queue.write { db in
            let oldest = try Row.fetchAll(
                db,
                sql: """
                    SELECT id, audioPath FROM takes WHERE startedAt < ? AND id IS NOT ?
                    ORDER BY startedAt LIMIT ?
                    """,
                arguments: [cutoff, kept?.uuidString, Self.mostTakesPerHold])
            let end = ContinuousClock.now + Self.longestStep
            var gone: [(id: String, audio: String?)] = []
            for row in oldest where gone.isEmpty || ContinuousClock.now < end {
                let id: String = row["id"]
                try db.execute(sql: "DELETE FROM fix_outcomes WHERE takeID = ?", arguments: [id])
                try db.execute(sql: "DELETE FROM takes WHERE id = ?", arguments: [id])
                gone.append((id, row["audioPath"]))
            }
            return gone
        }
    }

    // ADR 0007 D124
    private func removeAudio(of gone: [(id: String, audio: String?)]) throws {
        guard sweepsAudio else { return }
        var left = gone[...]
        do {
            while !left.isEmpty {
                queue.waitForOthers()
                try queue.inTransaction(.immediate) { db in
                    let end = ContinuousClock.now + Self.longestStep
                    repeat {
                        let take = left.removeFirst()
                        guard let audio = take.audio,
                            try Row.fetchOne(
                                db, sql: "SELECT 1 FROM takes WHERE id = ?", arguments: [take.id])
                                == nil
                        else { continue }
                        unlink(directory.appending(path: audio).path(percentEncoded: false))
                    } while !left.isEmpty && ContinuousClock.now < end
                    return .commit
                }
            }
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            Log.store.notice("audio of takes past their keeping left to the sweep")
        }
    }

    // ADR 0007 D101
    @discardableResult
    func removeUnclaimedAudio() throws -> Int {
        guard sweepsAudio else { return 0 }
        do {
            return try sweepUnclaimedAudio().removed
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            Log.store.notice("sealed audio sweep skipped while another connection writes")
            return 0
        }
    }

    func sweepUnclaimedAudio() throws -> (removed: Int, failure: POSIXError?) {
        var removed = 0
        var firstFailure: POSIXError?
        try queue.inTransaction(.immediate) { db in
            let claimed = Set(
                try String.fetchAll(
                    db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL"))
            for file in try sealedAudioFiles()
            where !claimed.contains("\(Self.takesDirectoryName)/\(file.lastPathComponent)") {
                if unlink(file.path(percentEncoded: false)) == 0 {
                    removed += 1
                    continue
                }
                let code = errno
                guard code != ENOENT else { continue }
                let error = POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
                firstFailure = firstFailure ?? error
                Log.store.error(
                    "sealed audio \(file.lastPathComponent, privacy: .public) not removed: \(error)"
                )
            }
            return .commit
        }
        if removed > 0 {
            Log.store.notice("removed \(removed) sealed audio files no take names")
        }
        return (removed, firstFailure)
    }

    func sealedAudioFiles() throws -> [URL] {
        let folder = directory.appending(path: Self.takesDirectoryName)
        do {
            return try FileManager.default.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false)
            )
            .filter { $0.hasSuffix(".m4a.enc") }
            .map { folder.appending(path: $0) }
        } catch let error as CocoaError
            where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile
        {
            return []
        }
    }

    // ADR 0007 D95
    /// When the oldest stored take started, nil with none.
    public func oldestTakeStart() throws -> Date? {
        try queue.read { db in
            try Double.fetchOne(db, sql: "SELECT MIN(startedAt) FROM takes")
                .map(Date.init(timeIntervalSinceReferenceDate:))
        }
    }
}
