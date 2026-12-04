import Foundation

/// One piece of a meeting's speech as text, heard on one track.
public struct MeetingLineRecord: Sendable, Equatable, Codable, Identifiable {
    /// Which recording a line was heard on.
    public enum Track: String, Sendable, Codable {
        /// The person's microphone.
        case you
        /// The call app's audio.
        case call
    }

    public var id: Int64
    public var track: Track
    /// The voice that said it; nil until the speaker pass sorts it, or after its speaker went.
    public var speakerID: UUID?
    /// Seconds from the meeting's start.
    public var start: TimeInterval
    public var end: TimeInterval
    /// What the recognizer heard, before shaping.
    public var heard: String
    /// The shaped text, or the person's fix of it.
    public var text: String
    /// Each heard word with its time.
    public var words: [MeetingWord]
    /// Whether the person changed the text.
    public var edited: Bool

    /// Creates a record; the store gives a line its id when it is appended.
    public init(
        id: Int64, track: Track, speakerID: UUID? = nil, start: TimeInterval, end: TimeInterval,
        heard: String, text: String, words: [MeetingWord] = [], edited: Bool = false
    ) {
        self.id = id
        self.track = track
        self.speakerID = speakerID
        self.start = start
        self.end = end
        self.heard = heard
        self.text = text
        self.words = words
        self.edited = edited
    }
}

/// One heard word and when it was said, in seconds from the meeting's start, kept to the millisecond.
public struct MeetingWord: Sendable, Equatable, Codable {
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval

    /// Creates a word.
    public init(text: String, start: TimeInterval, end: TimeInterval) {
        self.text = text
        self.start = start
        self.end = end
    }
}
