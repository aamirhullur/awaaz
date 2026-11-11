import AwaazCore
import AwaazStore
import Foundation

/// A deleted take kept in memory until the History window closes, so Undo can put it back with
/// its audio and what fixes to it did.
struct RemovedTake: Sendable {
    let record: TakeRecord
    let audio: Data?
    /// What fixes to the take's paste did, which go from the store with the take.
    var outcomes: [FixOutcome] = []
    /// The fixes to the take not yet enough to learn from, which go with it too.
    var pendingFixes: [PendingFix] = []
}
