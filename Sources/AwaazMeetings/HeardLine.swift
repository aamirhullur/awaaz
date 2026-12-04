/// One piece of a call as text, heard and shaped, before the merger keeps or drops it.
public struct HeardLine: Sendable, Equatable {
    /// One heard word and when it was said, in seconds from the meeting's start.
    public struct Word: Sendable, Equatable {
        public let text: String
        public let start: Double
        public let end: Double

        /// Creates a word.
        public init(text: String, start: Double, end: Double) {
            self.text = text
            self.start = start
            self.end = end
        }
    }

    public let track: Track
    /// Seconds from the meeting's start.
    public let start: Double
    public let end: Double
    /// The words as the recognizer heard them, in order.
    public let words: [Word]
    /// The text shaped from them, as the transcript shows it.
    public let text: String
    /// The RMS of the piece's voiced stretches.
    public let level: Float

    /// Creates a line.
    public init(
        track: Track, start: Double, end: Double, words: [Word], text: String, level: Float
    ) {
        self.track = track
        self.start = start
        self.end = end
        self.words = words
        self.text = text
        self.level = level
    }

    /// What the recognizer heard: its words with a space between each.
    public var heard: String { words.map(\.text).joined(separator: " ") }
}
