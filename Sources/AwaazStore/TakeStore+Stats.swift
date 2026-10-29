import Foundation
import GRDB

extension TakeStore {
    /// What the takes that started from `from` up to `to` add up to, every stored take in the
    /// span counted. Hours are read in `calendar`.
    ///
    /// The count and the time spoken are summed in SQL. Words, hours and misses are folded in
    /// Swift over a narrow projection of the span (start, final text, whether a receipt is
    /// there), so they split and trim exactly as the history does: SQLite has no whitespace
    /// split, and its local time is the process's zone, not `calendar`'s. A week of heavy use
    /// is under a thousand short texts read through the startedAt index, so no stored word
    /// count and no migration.
    public func stats(from: Date, to: Date, calendar: Calendar = .current) throws -> TakeStats {
        let bounds: StatementArguments = [
            from.timeIntervalSinceReferenceDate, to.timeIntervalSinceReferenceDate,
        ]
        return try queue.read { db in
            var stats = TakeStats(from: from, to: to)
            if let totals = try Row.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) AS takes, COALESCE(SUM(durationMs), 0) AS durationMs
                    FROM takes WHERE startedAt >= ? AND startedAt < ?
                    """,
                arguments: bounds)
            {
                stats.takes = totals["takes"]
                stats.durationMs = totals["durationMs"]
            }
            let rows = try Row.fetchCursor(
                db,
                sql: """
                    SELECT startedAt, finalText, receipt IS NOT NULL AS hasReceipt
                    FROM takes WHERE startedAt >= ? AND startedAt < ?
                    """,
                arguments: bounds)
            while let row = try rows.next() {
                let text: String = row["finalText"]
                let started = Date(timeIntervalSinceReferenceDate: row["startedAt"])
                stats.words += TakeStats.wordCount(text)
                stats.takesByHour[calendar.component(.hour, from: started)] += 1
                if TakeStats.didNotLand(finalText: text, hasReceipt: row["hasReceipt"]) {
                    stats.notLanded += 1
                }
            }
            return stats
        }
    }
}
