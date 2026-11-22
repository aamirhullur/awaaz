import AwaazCore
import AwaazStore
import Foundation

// ADR 0007 D24
struct RemovedTake: Sendable {
    let record: TakeRecord
    let audio: Data?
    let outcomes: [FixOutcome]
    let pendingFixes: [PendingFix]
}
