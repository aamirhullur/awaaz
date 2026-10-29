import Foundation

/// A stored take's transcript as the engine heard it, before any pass: what learning from fixes
/// replays a candidate rule over, and counts the heard words in.
public struct HeardTranscript: Sendable, Hashable {
    public var takeID: UUID
    public var startedAt: Date
    public var text: String

    /// Creates a transcript.
    public init(takeID: UUID, startedAt: Date, text: String) {
        self.takeID = takeID
        self.startedAt = startedAt
        self.text = text
    }
}
