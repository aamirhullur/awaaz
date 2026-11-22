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
    func removeUnclaimedAudio() throws -> Int {
        guard sweepsAudio else { return 0 }
        let folder = directory.appending(path: Self.takesDirectoryName)
        let files = FileManager.default
        var removed = 0
        do {
            try queue.inTransaction(.immediate) { db in
                let claimed = Set(
                    try String.fetchAll(
                        db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL"))
                let names = try files.contentsOfDirectory(
                    atPath: folder.path(percentEncoded: false))
                for name in names
                where name.hasSuffix(".m4a.enc")
                    && !claimed.contains("\(Self.takesDirectoryName)/\(name)")
                {
                    do {
                        try files.removeItem(at: folder.appending(path: name))
                        removed += 1
                    } catch {
                        Log.store.error(
                            "sealed audio \(name, privacy: .public) not removed: \(error)")
                    }
                }
                return .commit
            }
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            Log.store.notice("sealed audio sweep skipped while another connection writes")
            return 0
        }
        if removed > 0 {
            Log.store.notice("removed \(removed) sealed audio files no take names")
        }
        return removed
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
