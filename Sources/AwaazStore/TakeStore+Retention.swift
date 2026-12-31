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
    // ADR 0007 D122
    private static let longestHold: Duration = .milliseconds(4)

    private func deleteOldestTakes(
        startedBefore cutoff: Double, keeping kept: UUID?
    ) throws -> [(id: String, audio: String?)] {
        // ADR 0007 D124
        try queue.giveWay()
        return try queue.write { db in
            let oldest = try Row.fetchAll(
                db,
                sql: """
                    SELECT id, audioPath FROM takes WHERE startedAt < ? AND id IS NOT ?
                    ORDER BY startedAt LIMIT ?
                    """,
                arguments: [cutoff, kept?.uuidString, Self.mostTakesPerHold])
            let end = ContinuousClock.now + Self.longestHold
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
                    let end = ContinuousClock.now + Self.longestHold
                    repeat {
                        let take = left.removeFirst()
                        guard let audio = take.audio, try !TakeRow.exists(db, key: take.id) else {
                            continue
                        }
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
    func removeUnclaimedAudio(
        among listed: [String]? = nil, changedBefore limit: Date? = nil,
        reached: (HousekeepingPoint) -> Void = { _ in }
    ) throws -> Int {
        guard sweepsAudio else { return 0 }
        do {
            return try sweepUnclaimedAudio(
                among: listed ?? sealedAudioFiles(), changedBefore: limit, reached: reached)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            Log.store.notice("sealed audio sweep skipped while another connection writes")
            return 0
        }
    }

    // ADR 0007 D101
    func sweepUnclaimedAudio(
        among listed: [String], changedBefore limit: Date? = nil,
        reached: (HousekeepingPoint) -> Void = { _ in }
    ) throws -> Int {
        guard !queue.isClosing else { throw TakeStoreError.closed }
        var left = try unclaimed(among: listed, reached: reached)[...]
        var removed = 0
        while !left.isEmpty {
            reached(.removing)
            queue.waitForOthers()
            try queue.inTransaction(.immediate) { db in
                let end = ContinuousClock.now + Self.longestHold
                repeat {
                    let name = left.removeFirst()
                    let take = String(name.dropLast(Self.sealedAudioSuffix.count))
                    guard try !TakeRow.exists(db, key: take) else { continue }
                    let path = directory.appending(path: Self.takesPrefix + name)
                        .path(percentEncoded: false)
                    if let limit, !Self.wasChanged(path, before: limit) { continue }
                    let code = unlink(path) == 0 ? 0 : errno
                    if code == 0 {
                        removed += 1
                        reached(.removed)
                    } else if code != ENOENT {
                        let error = POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
                        Log.store.error(
                            "sealed audio \(name, privacy: .public) not removed: \(error)")
                    }
                } while !left.isEmpty && ContinuousClock.now < end
                return .commit
            }
        }
        if removed > 0 {
            Log.store.notice("removed \(removed) sealed audio files no take names")
        }
        return removed
    }

    private static let rowsPerRead = 500

    private func unclaimed(
        among listed: [String], reached: (HousekeepingPoint) -> Void
    ) throws -> [String] {
        var left = Set(listed)
        // ADR 0007 D101
        let claims: [(sql: String, start: DatabaseValue)] = [
            (
                """
                SELECT id AS place,
                    '\(Self.takesPrefix)' || id || '\(Self.sealedAudioSuffix)' AS path
                FROM takes WHERE id > ? ORDER BY id LIMIT ?
                """, "".databaseValue
            ),
            (
                """
                SELECT rowid AS place, audioPath AS path
                FROM takes WHERE rowid > ? ORDER BY rowid LIMIT ?
                """, 0.databaseValue
            ),
        ]
        for (sql, start) in claims {
            var place = start
            while !left.isEmpty {
                reached(.readingClaims)
                queue.waitForOthers()
                let rows = try queue.read { db in
                    try Row.fetchAll(db, sql: sql, arguments: [place, Self.rowsPerRead])
                }
                for row in rows {
                    guard let path: String = row["path"], path.hasPrefix(Self.takesPrefix) else {
                        continue
                    }
                    left.remove(String(path.dropFirst(Self.takesPrefix.count)))
                }
                guard rows.count == Self.rowsPerRead, let last = rows.last else { break }
                place = last["place"]
            }
        }
        return left.sorted()
    }

    // ADR 0007 D122
    private static func wasChanged(_ path: String, before limit: Date) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        return [info.st_birthtimespec, info.st_mtimespec].allSatisfy { time in
            Double(time.tv_sec) + Double(time.tv_nsec) / 1e9 < limit.timeIntervalSince1970
        }
    }

    static func isSealedAudio(_ name: String) -> Bool { name.hasSuffix(sealedAudioSuffix) }

    func sealedAudioFiles() throws -> [String] {
        let folder = directory.appending(path: Self.takesDirectoryName)
        do {
            return try FileManager.default.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false)
            ).filter(Self.isSealedAudio)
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
