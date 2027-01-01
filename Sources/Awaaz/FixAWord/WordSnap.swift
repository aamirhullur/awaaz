import Foundation

// ADR 0009 D43
nonisolated enum WordSnap {
    static func range(_ selection: NSRange, in text: String) -> NSRange {
        guard selection.length > 0, let selected = Range(selection, in: text) else {
            return selection
        }
        let words = trimmed(selected, in: text)
        var lower = words.lowerBound
        var upper = words.upperBound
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

    static func trimmed(
        _ range: Range<String.Index>, in text: String
    ) -> Range<String.Index> {
        let words = text[range].drop(while: \.isWhitespace)
        let last = words.lastIndex { !$0.isWhitespace }
        return words.startIndex..<(last.map { words.index(after: $0) } ?? words.startIndex)
    }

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

    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]
}
