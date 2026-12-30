import AwaazStore
import Foundation

// ADR 0001 D9
enum MissedTake {
    static func didNotLand(_ record: TakeRecord) -> Bool {
        TakeStats.didNotLand(
            finalText: record.finalText, hasReceipt: record.receipt != nil,
            cancelled: record.cancelled)
    }
}
