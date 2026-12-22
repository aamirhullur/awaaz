// ADR 0007 D120
/// A name the talk of a meeting points at for a voice that has none, kept as a question for the person until the voice has a name.
public struct SpeakerClue: Sendable, Equatable {
    /// How the talk points at the name.
    public enum Kind: String, Sendable {
        /// The voice said its own name.
        case introduced
        /// Someone asked for the person by name and the voice answered.
        case asked
        /// Someone greeted the person by name right before the voice spoke.
        case greeted
        /// Someone thanked the person by name right after the voice spoke.
        case thanked
        /// Everyone else invited had a named voice when the call ended, and only this one is left.
        case last
    }

    public var name: String
    public var kind: Kind
    /// The meeting's line the words are in, whose speaker said them.
    public var line: Int64
    /// The words as that line has them, with "..." where a long sentence was cut.
    public var words: String

    /// Creates a clue.
    public init(name: String, kind: Kind, line: Int64, words: String) {
        self.name = name
        self.kind = kind
        self.line = line
        self.words = words
    }
}
