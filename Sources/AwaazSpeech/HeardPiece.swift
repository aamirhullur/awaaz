import AwaazCore

/// What an engine heard in one piece of audio: its text, and each word with when it was heard.
public struct HeardPiece: Sendable, Equatable {
    /// One word as the text writes it, with when it was heard and how sure the engine was.
    public typealias Word = HeardWord

    /// The words, in order.
    public let words: [Word]

    /// Creates a heard piece from its words.
    public init(words: [Word]) {
        self.words = words
    }

    /// The piece's text: its words with a space between each.
    public var text: String { words.map(\.text).joined(separator: " ") }
}
