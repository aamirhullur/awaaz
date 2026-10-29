/// A deterministic "say X, write Y" rule applied before any rewriting: the spoken form is matched
/// whole and case-insensitively, and an all-lowercase written form follows the spoken word's
/// capitalization.
public struct Replacement: Sendable, Hashable, Codable {
    /// The form the recognizer produces.
    public var spoken: String
    /// What goes into the text instead.
    public var written: String

    /// Creates a replacement.
    public init(spoken: String, written: String) {
        self.spoken = spoken
        self.written = written
    }

    /// One side of a rule as rules are told apart: lowercase, each run of whitespace one space,
    /// none at either end. The shaper matches the spoken side case-insensitively, so two spoken
    /// forms with the same key are the same rule.
    public static func key(_ side: String) -> String {
        side.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
