import Foundation

extension Character {
    var isLetterOrNumber: Bool { isLetter || isNumber }
}

// ADR 0008 D92
struct TextToken {
    let text: Substring
    let isWord: Bool
    // ADR 0009 D76
    let range: Range<Int>

    var string: String { String(text) }

    static func words(in text: String) -> [TextToken] {
        tokenize(text[...]).filter(\.isWord)
    }

    static func tokenize(_ text: Substring) -> [TextToken] {
        var tokens: [TextToken] = []
        var index = text.startIndex
        var offset = 0
        while index < text.endIndex {
            let isWord = isWordCharacter(at: index, in: text)
            var end = text.index(after: index)
            while end < text.endIndex, isWordCharacter(at: end, in: text) == isWord {
                end = text.index(after: end)
            }
            let part = text[index..<end]
            let next = offset + part.utf16.count
            tokens.append(TextToken(text: part, isWord: isWord, range: offset..<next))
            index = end
            offset = next
        }
        return tokens
    }

    // ADR 0008 D93
    private static func isWordCharacter(at index: String.Index, in text: Substring) -> Bool {
        if text[index].isLetterOrNumber { return true }
        guard text[index] == "'", index > text.startIndex,
            let following = text[text.index(after: index)...].first
        else { return false }
        return text[text.index(before: index)].isLetterOrNumber && following.isLetterOrNumber
    }

    var normalized: String {
        if isWord { return text.lowercased() }
        return text.allSatisfy(\.isWhitespace)
            ? " " : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
