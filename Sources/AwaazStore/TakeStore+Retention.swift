import Foundation
import GRDB
import os

extension TakeStore {
    /// How many takes started before `date`, leaving out `kept`: what `deleteTakes(startedBefore:
    /// keeping:)` would remove now, for the question asked before it runs.
    public func countTakes(startedBefore date: Date, keeping kept: UUID? = nil) throws -> Int {
        try queue.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM takes WHERE startedAt < ? AND id IS NOT ?",
                arguments: [date.timeIntervalSinceReferenceDate, kept?.uuidString]) ?? 0
        }
    }

    /// Removes every take that started before `date` but `kept`, with what fixes to them did and
    /// their sealed audio, as Keep takes for does. Fix outcomes left by takes already gone and
    /// noted before `date` go too, since they hold the pasted and typed text. The dictionary,
    /// the replacements learned from these takes, the pending fixes and the profiles stay.
    /// Returns how many takes it removed.
    @discardableResult
    public func deleteTakes(startedBefore date: Date, keeping kept: UUID? = nil) throws -> Int {
        let cutoff = date.timeIntervalSinceReferenceDate
        let audioPaths = try queue.write { db -> [String?] in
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
            return rows.map { $0["audioPath"] }
        }
        // The rows are gone either way; a sealed file that will not go is logged, not retried.
        for path in audioPaths.compactMap(\.self) {
            do {
                try removeIfPresent(directory.appending(path: path))
            } catch {
                Log.store.error("sealed audio \(path, privacy: .public) not removed: \(error)")
            }
        }
        if !audioPaths.isEmpty {
            Log.store.info("Deleted \(audioPaths.count) takes past their keeping")
        }
        return audioPaths.count
    }

    /// When the oldest stored take started, nil with none: the next moment Keep takes for has
    /// anything to remove is this plus its window.
    public func oldestTakeStart() throws -> Date? {
        try queue.read { db in
            try Double.fetchOne(db, sql: "SELECT MIN(startedAt) FROM takes")
                .map(Date.init(timeIntervalSinceReferenceDate:))
        }
    }
}
