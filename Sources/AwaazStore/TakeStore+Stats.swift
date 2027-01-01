import Foundation
import GRDB

extension TakeStore {
    // ADR 0007 D97
    /// What the takes that started from `from` up to `to` add up to, every stored take in the span counted, hours read in `calendar`.
    public func stats(from: Date, to: Date, calendar: Calendar = .current) throws -> TakeStats {
        try queue.read { db in
            var stats = TakeStats(from: from, to: to)
            let rows = try Row.fetchCursor(
                db,
                sql: """
                    SELECT startedAt, durationMs, finalText, receipt IS NOT NULL AS hasReceipt,
                        cancelled
                    FROM takes WHERE startedAt >= ? AND startedAt < ?
                    """,
                arguments: [
                    from.timeIntervalSinceReferenceDate, to.timeIntervalSinceReferenceDate,
                ])
            while let row = try rows.next() {
                let text: String = row["finalText"]
                let started = Date(timeIntervalSinceReferenceDate: row["startedAt"])
                stats.takes += 1
                stats.durationMs += row["durationMs"] as Int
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
