/// A spoken trigger phrase, such as "my email", that expands verbatim to saved text.
public struct Snippet: Sendable, Hashable, Codable {
    /// The words that trigger the expansion, matched whole and case-insensitively.
    public var trigger: String
    /// The text inserted in their place, exactly as saved.
    public var text: String

    /// Creates a snippet.
    public init(trigger: String, text: String) {
        self.trigger = trigger
        self.text = text
    }
}
