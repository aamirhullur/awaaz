import AwaazStore
import Foundation

/// A deleted take kept in memory until the History window closes, so Undo can put it back with
/// its audio.
struct RemovedTake: Sendable {
    let record: TakeRecord
    let audio: Data?
}
