import Foundation

/// A finished m4a for one take, ready for the store.
nonisolated struct RecordedAudio: Sendable {
    let url: URL
    /// Seconds of audio in the file.
    let duration: TimeInterval
}
