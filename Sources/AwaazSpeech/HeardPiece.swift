/// What an engine heard in one piece of audio: its text, and each word with when it was heard.
public struct HeardPiece: Sendable, Equatable {
    /// One word as the text writes it, with any punctuation the engine put after it.
    public struct Word: Sendable, Equatable {
        public let text: String
        /// When the engine emitted the word, in seconds from the piece's start: an emission time, which can sit a little after the word was spoken, not an alignment.
        public let start: Double
        /// When the word's last part was emitted, or the piece ended, in seconds from the piece's start.
        public let end: Double
        /// The engine's lowest token confidence in the word, 0 to 1.
        public let confidence: Float

        /// Creates a word.
        public init(text: String, start: Double, end: Double, confidence: Float) {
            self.text = text
            self.start = start
            self.end = end
            self.confidence = confidence
        }
    }

    /// The words, in order.
    public let words: [Word]

    /// Creates a heard piece from its words.
    public init(words: [Word]) {
        self.words = words
    }

    /// The piece's text: its words with a space between each.
    public var text: String { words.map(\.text).joined(separator: " ") }
}
