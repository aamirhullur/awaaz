import Foundation

/// A selection in a take's text snapped to whole words: an end that falls inside a word moves
/// out to that word's edge, and whitespace at either end is dropped, so a drag that starts or
/// stops mid-word still selects the words the fix is for. Punctuation beside a word is left as
/// the selection has it.
nonisolated enum WordSnap {
    /// `selection` widened to the words it touches and trimmed of whitespace; an empty or
    /// out-of-range selection comes back as it is, and one of only whitespace comes back empty
    /// at its start.
    static func range(_ selection: NSRange, in text: String) -> NSRange {
        guard selection.length > 0, let selected = Range(selection, in: text) else {
            return selection
        }
        var lower = selected.lowerBound
        var upper = selected.upperBound
        while lower < upper, text[lower].isWhitespace {
            lower = text.index(after: lower)
        }
        while upper > lower, text[text.index(before: upper)].isWhitespace {
            upper = text.index(before: upper)
        }
        guard lower < upper else {
            return NSRange(location: selection.location, length: 0)
        }
        while lower > text.startIndex, isWordCharacter(at: lower, in: text),
            isWordCharacter(at: text.index(before: lower), in: text)
        {
            lower = text.index(before: lower)
        }
        while upper < text.endIndex, isWordCharacter(at: upper, in: text),
            isWordCharacter(at: text.index(before: upper), in: text)
        {
            upper = text.index(after: upper)
        }
        return NSRange(lower..<upper, in: text)
    }

    /// Letters, digits and underscores belong to a word, and so does an apostrophe with a letter
    /// on each side, as in "don't".
    private static func isWordCharacter(at index: String.Index, in text: String) -> Bool {
        let character = text[index]
        if character.isLetter || character.isNumber || character == "_" {
            return true
        }
        guard apostrophes.contains(character), index > text.startIndex else { return false }
        let after = text.index(after: index)
        return after < text.endIndex && text[text.index(before: index)].isLetter
            && text[after].isLetter
    }

    /// The typewriter apostrophe and the typographic one.
    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]
}
