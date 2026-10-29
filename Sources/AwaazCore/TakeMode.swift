/// How a take turns speech into text: cleaned up, verbatim, or applied to a selection.
public enum TakeMode: Sendable, Equatable, Codable {
    /// Clean the transcript up with the writer before inserting it.
    case dictate
    /// Insert the transcript as heard with only the spoken commands applied: no replacements,
    /// snippets or writing.
    case raw
    /// Rewrite the selected text according to the spoken instruction.
    case rewrite(selection: String)
}
