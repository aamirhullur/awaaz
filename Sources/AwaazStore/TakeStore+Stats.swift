import Foundation
import GRDB

extension TakeStore {
    // ADR 0007 D97
    /// What the takes that started from `from` up to `to` add up to, every stored take in the span counted, hours read in `calendar`.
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
                    SELECT startedAt, finalText, receipt IS NOT NULL AS hasReceipt, cancelled
                    FROM takes WHERE startedAt >= ? AND startedAt < ?
                    """,
                arguments: bounds)
            while let row = try rows.next() {
                let text: String = row["finalText"]
                let started = Date(timeIntervalSinceReferenceDate: row["startedAt"])
                stats.words += TakeStats.wordCount(text)
                stats.takesByHour[calendar.component(.hour, from: started)] += 1
                if TakeStats.didNotLand(
                    finalText: text, hasReceipt: row["hasReceipt"], cancelled: row["cancelled"])
                {
                    stats.notLanded += 1
                }
            }
            return stats
        }
    }
}
