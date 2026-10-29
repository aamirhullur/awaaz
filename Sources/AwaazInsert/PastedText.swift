import AwaazCore

/// What a paste writes for a take's text.
public enum PastedText {
    /// Punctuation that sits against the word before it, so no space goes in front of it.
    static let closing: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "}"]

    /// The take's text with one space after it, so the next take or the next typed word starts
    /// clear of it (2026-10-05). A rewrite replaces a selection exactly,
    /// and text already ending in whitespace, such as a spoken new line, gets nothing.
    ///
    /// `around` fits the text to where it lands, when the field could be read: a space goes in
    /// front when the caret sits right after a word or closing punctuation, so a take said
    /// after typing does not run into it, and the space after is left out when a space or
    /// closing punctuation already follows. With nil the text is spaced as described above.
    public static func of(
        _ text: String, mode: TakeMode, around: CaretSurroundings? = nil
    ) -> String {
        if case .rewrite = mode { return text }
        guard let first = text.first, let last = text.last else { return text }
        var pasted = text
        if let before = around?.before, endsAWord(before), !first.isWhitespace,
            !closing.contains(first)
        {
            pasted = " " + pasted
        }
        if !last.isWhitespace, !alreadySeparated(around?.after) {
            pasted += " "
        }
        return pasted
    }

    /// Whether text pasted right after `character` would run into it.
    private static func endsAWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || closing.contains(character)
    }

    /// Whether what follows the caret already stands clear of the pasted text. A new line does
    /// not: the caret is at the end of its line, where the next take or typed word follows.
    private static func alreadySeparated(_ after: Character?) -> Bool {
        guard let after else { return false }
        return (after.isWhitespace && !after.isNewline) || closing.contains(after)
    }
}
