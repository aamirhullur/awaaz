import AwaazStore
import Foundation

// ADR 0001 D9
enum MissedTake {
    static func didNotLand(_ record: TakeRecord) -> Bool {
        TakeStats.didNotLand(finalText: record.finalText, hasReceipt: record.receipt != nil)
    }

    static func count(
        in rows: [HistoryRow], on day: Date, calendar: Calendar = .current
    ) -> Int {
        rows.count { $0.didNotLand && calendar.isDate($0.startedAt, inSameDayAs: day) }
    }
}
