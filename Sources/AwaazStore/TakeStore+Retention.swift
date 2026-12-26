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
        let removed = try queue.write { db -> Int in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, audioPath FROM takes WHERE startedAt < ? AND id IS NOT ?",
                arguments: [cutoff, kept?.uuidString])
            for row in rows {
                let id: String = row["id"]
                try db.execute(sql: "DELETE FROM fix_outcomes WHERE takeID = ?", arguments: [id])
                try db.execute(sql: "DELETE FROM takes WHERE id = ?", arguments: [id])
            }
            try db.execute(
                sql: """
                    DELETE FROM fix_outcomes
                    WHERE at < ? AND takeID NOT IN (SELECT id FROM takes)
                    """,
                arguments: [cutoff])
            return rows.count
        }
        try removeUnclaimedAudio()
        if removed > 0 {
            Log.store.info("Deleted \(removed) takes past their keeping")
        }
        return removed
    }

    // ADR 0007 D101
    @discardableResult
    func removeUnclaimedAudio(
        among listed: [String]? = nil, changedBefore limit: Date? = nil,
        passing: () -> Bool = { true }, reached: (HousekeepingPoint) -> Void = { _ in }
    ) throws -> Int {
        guard sweepsAudio else { return 0 }
        do {
            return try sweepUnclaimedAudio(
                among: listed ?? sealedAudioFiles(), changedBefore: limit, givingWay: true,
                passing: passing, reached: reached
            ).removed
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            Log.store.notice("sealed audio sweep skipped while another connection writes")
            return 0
        }
    }

    // ADR 0007 D101
    func sweepUnclaimedAudio(
        among listed: [String], changedBefore limit: Date? = nil, givingWay: Bool = false,
        passing: () -> Bool = { true }, reached: (HousekeepingPoint) -> Void = { _ in }
    ) throws -> (removed: Int, failure: POSIXError?) {
        guard !queue.isClosing else { throw TakeStoreError.closed }
        let left = try unclaimed(
            among: listed, givingWay: givingWay, passing: passing, reached: reached)
        var next = left.startIndex
        var removed = 0
        var firstFailure: POSIXError?
        while next < left.endIndex {
            reached(.removing)
            if givingWay { try giveWay(passing) }
            try queue.inTransaction(.immediate) { db in
                let end = ContinuousClock.now + Self.longestHold
                repeat {
                    let name = left[next]
                    next += 1
                    guard try !Self.isClaimed(name, db) else { continue }
                    if let limit, !wasChanged(name, before: limit) { continue }
                    switch removeSealedAudio(name) {
                    case nil:
                        removed += 1
                        reached(.removed)
                    case .some(let error) where error.code == .ENOENT: break
                    case .some(let error):
                        firstFailure = firstFailure ?? error
                        Log.store.error(
                            "sealed audio \(name, privacy: .public) not removed: \(error)")
                    }
                } while next < left.endIndex && ContinuousClock.now < end
                return .commit
            }
        }
        if removed > 0 {
            Log.store.notice("removed \(removed) sealed audio files no take names")
        }
        return (removed, firstFailure)
    }

    // ADR 0007 D122
    private static let longestHold: Duration = .milliseconds(4)
    private static let rowsPerRead = 500

    // ADR 0007 D124
    private func giveWay(_ passing: () -> Bool) throws {
        guard passing() else { throw TakeStoreError.closed }
        queue.waitForOthers()
    }

    private func unclaimed(
        among listed: [String], givingWay: Bool, passing: () -> Bool,
        reached: (HousekeepingPoint) -> Void
    ) throws -> [String] {
        var left = Set(listed)
        var lastID = ""
        while !left.isEmpty {
            reached(.readingClaims)
            if givingWay { try giveWay(passing) }
            let ids = try queue.read { db in
                try String.fetchAll(
                    db, sql: "SELECT id FROM takes WHERE id > ? ORDER BY id LIMIT ?",
                    arguments: [lastID, Self.rowsPerRead])
            }
            for id in ids { left.remove(id + Self.sealedAudioSuffix) }
            guard ids.count == Self.rowsPerRead, let last = ids.last else { break }
            lastID = last
        }
        // ADR 0007 D101
        var lastRow: Int64 = 0
        while !left.isEmpty {
            reached(.readingClaims)
            if givingWay { try giveWay(passing) }
            let rows = try queue.read { db in
                try Row.fetchAll(
                    db,
                    sql: """
                        SELECT rowid AS at, audioPath FROM takes
                        WHERE rowid > ? ORDER BY rowid LIMIT ?
                        """,
                    arguments: [lastRow, Self.rowsPerRead]
                ).map { (at: $0["at"] as Int64, path: $0["audioPath"] as String?) }
            }
            for row in rows {
                guard let path = row.path, path.hasPrefix(Self.takesPrefix) else { continue }
                left.remove(String(path.dropFirst(Self.takesPrefix.count)))
            }
            guard rows.count == Self.rowsPerRead, let last = rows.last else { break }
            lastRow = last.at
        }
        return left.sorted()
    }

    private static func isClaimed(_ name: String, _ db: Database) throws -> Bool {
        try Bool.fetchOne(
            db, sql: "SELECT EXISTS (SELECT 1 FROM takes WHERE id = ?)",
            arguments: [String(name.dropLast(sealedAudioSuffix.count))]) ?? true
    }

    // ADR 0007 D122
    private func wasChanged(_ name: String, before limit: Date) -> Bool {
        let file = directory.appending(path: Self.takesPrefix + name)
        var info = stat()
        guard lstat(file.path(percentEncoded: false), &info) == 0 else { return false }
        return [info.st_birthtimespec, info.st_mtimespec].allSatisfy { time in
            Double(time.tv_sec) + Double(time.tv_nsec) / 1e9 < limit.timeIntervalSince1970
        }
    }

    private func removeSealedAudio(_ name: String) -> POSIXError? {
        let file = directory.appending(path: Self.takesPrefix + name)
        guard unlink(file.path(percentEncoded: false)) != 0 else { return nil }
        return POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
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
