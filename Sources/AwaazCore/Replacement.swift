// ADR 0008 D109
/// A deterministic "say X, write Y" rule applied before any rewriting.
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

    // ADR 0008 D108
    /// One side of a rule as rules are told apart: lowercase, each run of whitespace one space, none at either end.
    public static func key(_ side: String) -> String {
        side.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
