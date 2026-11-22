import AwaazCore

/// What a paste writes for a take's text.
public enum PastedText {
    static let closing: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "}"]

    // ADR 0005 D243
    /// The take's text with one space after it, fitted to the caret surroundings; none for a rewrite or text ending in whitespace.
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

    private static func endsAWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || closing.contains(character)
    }

    // ADR 0005 D142
    private static func alreadySeparated(_ after: Character?) -> Bool {
        guard let after else { return false }
        return (after.isWhitespace && !after.isNewline) || closing.contains(after)
    }
}
