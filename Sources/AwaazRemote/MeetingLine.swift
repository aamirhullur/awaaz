import Foundation

/// One line of a meeting, as a script compares it.
public struct MeetingLine: Sendable, Equatable, Codable {
    /// Which recording a line was heard on.
    public enum Track: String, Sendable, Codable {
        /// The person's microphone.
        case you
        /// The call app's audio.
        case them
    }

    /// Seconds from the meeting's start.
    public let start: Double
    public let end: Double
    public let track: Track
    /// The name the Meetings page shows for its voice, such as You, Priya, Speaker 2 or Them.
    public let speaker: String
    /// The voice's id; nil before its voices are sorted.
    public let speakerID: UUID?
    public let text: String
    /// The moments the person marked while it was said, in seconds from the meeting's start.
    public let marks: [Double]

    /// Makes a line.
    public init(
        start: Double, end: Double, track: Track, speaker: String, speakerID: UUID?,
        text: String, marks: [Double]
    ) {
        self.start = start
        self.end = end
        self.track = track
        self.speaker = speaker
        self.speakerID = speakerID
        self.text = text
        self.marks = marks
    }
}
