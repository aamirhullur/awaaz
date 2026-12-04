import Foundation

/// A span when Google Meet showed one person speaking, which names a voice by vote after the call.
public struct SpeakingMark: Sendable, Equatable, Codable {
    public var name: String
    /// Seconds from the meeting's start.
    public var start: TimeInterval
    public var end: TimeInterval

    /// Creates a mark.
    public init(name: String, start: TimeInterval, end: TimeInterval) {
        self.name = name
        self.start = start
        self.end = end
    }
}
