import AwaazStore
import Foundation

// ADR 0001 D9
nonisolated enum MissedTake {
    static func didNotLand(_ record: TakeRecord) -> Bool {
        TakeStats.didNotLand(finalText: record.finalText, hasReceipt: record.receipt != nil)
    }
}
