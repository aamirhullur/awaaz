import Foundation

/// A maximal run of word characters, or of everything else: how the shaping passes split text so
/// that what they do not change is put back byte for byte.
struct TextToken {
    let text: Substring
    let isWord: Bool

    /// Splits `text` into alternating word and separator runs.
    static func tokenize(_ text: Substring) -> [TextToken] {
        var tokens: [TextToken] = []
        var index = text.startIndex
        while index < text.endIndex {
            let isWord = isWordCharacter(at: index, in: text)
            var end = text.index(after: index)
            while end < text.endIndex, isWordCharacter(at: end, in: text) == isWord {
                end = text.index(after: end)
            }
            tokens.append(TextToken(text: text[index..<end], isWord: isWord))
            index = end
        }
        return tokens
    }

    /// Letters and digits make words; an apostrophe does too when it sits between two of them,
    /// so "it's" is one word and a quoted 'word' is not.
    private static func isWordCharacter(at index: String.Index, in text: Substring) -> Bool {
        let character = text[index]
        if character.isLetter || character.isNumber { return true }
        guard character == "'", index > text.startIndex else { return false }
        let next = text.index(after: index)
        guard next < text.endIndex else { return false }
        let previous = text[text.index(before: index)]
        let following = text[next]
        return (previous.isLetter || previous.isNumber)
            && (following.isLetter || following.isNumber)
    }

    /// Whitespace runs compare equal to one space; anything else compares trimmed.
    static func normalize(_ separator: Substring) -> String {
        separator.allSatisfy(\.isWhitespace)
            ? " " : separator.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
