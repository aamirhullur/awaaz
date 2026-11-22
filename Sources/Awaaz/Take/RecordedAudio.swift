import Foundation

nonisolated struct RecordedAudio: Sendable {
    let url: URL
    let duration: TimeInterval
}
