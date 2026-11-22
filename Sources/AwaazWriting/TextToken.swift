import Foundation

// ADR 0008 D92
struct TextToken {
    let text: Substring
    let isWord: Bool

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

    // ADR 0008 D93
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

    static func normalize(_ separator: Substring) -> String {
        separator.allSatisfy(\.isWhitespace)
            ? " " : separator.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
