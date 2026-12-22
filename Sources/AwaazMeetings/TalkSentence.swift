import Foundation

// ADR 0017 D58
struct TalkSentence: Sendable {
    struct Word: Sendable {
        let key: String
        let isCapital: Bool
        var ends = false
        let range: Range<String.Index>
    }

    let words: [Word]
    let keys: [String]
    let isQuestion: Bool

    private init(_ words: [Word], isQuestion: Bool) {
        self.words = words
        self.keys = words.map(\.key)
        self.isQuestion = isQuestion
    }

    func key(at index: Int) -> String? {
        keys.indices.contains(index) ? keys[index] : nil
    }

    func ends(at index: Int) -> Bool {
        !words.indices.contains(index) || words[index].ends
    }

    func clause(from start: Int) -> ArraySlice<String> {
        let end = words[start...].firstIndex(where: \.ends) ?? words.count - 1
        return keys[start...end]
    }

    // ADR 0017 D59
    var tag: Int? {
        let start = words.dropLast().lastIndex(where: \.ends).map { $0 + 1 } ?? 0
        return isQuestion && TalkWords.tags.contains(Array(keys[start...])) ? start : nil
    }

    func isTagged(after index: Int) -> Bool {
        guard let tag, tag > index else { return false }
        return !(index..<tag - 1).contains { ends(at: $0) }
    }

    static func split(_ text: String) -> [TalkSentence] {
        var sentences: [TalkSentence] = []
        var words: [Word] = []
        var index = text.startIndex
        while index < text.endIndex {
            var end = text.index(after: index)
            if isLetter(text[index]) {
                while end < text.endIndex, isLetter(text[end]) || isApostrophe(at: end, in: text) {
                    end = text.index(after: end)
                }
                words.append(
                    Word(
                        key: key(text[index..<end]), isCapital: text[index].isUppercase,
                        range: index..<end))
            } else if stops.contains(text[index]) {
                while end < text.endIndex, stops.contains(text[end]) {
                    end = text.index(after: end)
                }
                let run = text[index..<end]
                let isInside =
                    end < text.endIndex && isLetter(text[end])
                    && !run.contains(where: \.isNewline)
                let isShortened =
                    run == "."
                    && words.last.map { TalkWords.abbreviations.contains($0.key) } == true
                if !isInside, !isShortened, !words.isEmpty {
                    sentences.append(closed(words, isQuestion: run.contains("?")))
                    words = []
                }
            } else if !words.isEmpty,
                pauses.contains(text[index]) || text[index...].hasPrefix("--")
            {
                words[words.count - 1].ends = true
            }
            index = end
        }
        if !words.isEmpty { sentences.append(closed(words, isQuestion: false)) }
        return sentences
    }

    static func key(_ word: some StringProtocol) -> String {
        let folded = String(word).replacing("\u{2019}", with: "'")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        return String(folded.map { strokes[$0] ?? $0 })
    }

    private static let strokes: [Character: Character] = [
        "\u{F8}": "o", "\u{142}": "l", "\u{111}": "d",
    ]
    private static let stops: Set<Character> = [".", "!", "?", "\u{2026}", "\n", "\r\n"]
    private static let pauses: Set<Character> = [
        ",", ";", ":", "\"", "(", ")", "\u{2014}", "\u{2013}", "\u{201C}", "\u{201D}",
    ]

    private static func closed(_ words: [Word], isQuestion: Bool) -> TalkSentence {
        var words = words
        words[words.count - 1].ends = true
        return TalkSentence(words, isQuestion: isQuestion)
    }

    private static func isLetter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    private static func isApostrophe(at index: String.Index, in text: String) -> Bool {
        let next = text.index(after: index)
        return (text[index] == "'" || text[index] == "\u{2019}") && next < text.endIndex
            && isLetter(text[next])
    }
}
