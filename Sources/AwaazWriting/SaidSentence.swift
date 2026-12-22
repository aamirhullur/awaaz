// ADR 0020 D2
struct SaidSentence {
    struct Word {
        let text: String
        let start: String.Index
        let isCapitalized: Bool
        var pauses: Bool
    }

    static let longest = 32

    let range: Range<String.Index>
    let asks: Bool
    let isLong: Bool
    let words: [Word]
    let lead: Int
    let concludes: Bool
    let agrees: Bool

    init(_ range: Range<String.Index>, of text: String) {
        self.range = range
        asks = text[range].suffix(3).contains("?")
        let spoken = Self.words(in: text[range])
        isLong = spoken.count > Self.longest
        words = Self.withoutStumbles(spoken)
        (lead, concludes, agrees) = Self.opening(of: words)
    }

    subscript(_ index: Int) -> String {
        words.indices.contains(index) ? words[index].text : ""
    }

    var shown: Range<String.Index> {
        guard lead > 0, lead < words.count, words[lead].isCapitalized,
            !words[..<lead].contains(where: { SaidLexicon.joining.contains($0.text) })
        else { return range }
        return words[lead].start..<range.upperBound
    }

    func starts(_ phrase: [String], at index: Int) -> Bool {
        phrase.indices.allSatisfy { self[index + $0] == phrase[$0] }
    }

    func place(of phrases: [[String]], in run: Range<Int>) -> Int? {
        run.first { index in
            phrases.contains { index + $0.count <= run.upperBound && starts($0, at: index) }
        }
    }

    func holds(_ phrases: [[String]], in run: Range<Int>? = nil) -> Bool {
        place(of: phrases, in: run ?? words.indices) != nil
    }

    func holds(_ list: Set<String>, in run: Range<Int>? = nil) -> Bool {
        words[run ?? words.indices].contains { list.contains($0.text) }
    }

    func content(in run: Range<Int>? = nil) -> [String] {
        words[run ?? words.indices].map(\.text).filter {
            ($0.count > 1 && !SaidLexicon.function.contains($0)) || $0.allSatisfy(\.isNumber)
        }
    }

    func phraseEnd(from index: Int) -> Int {
        let pause = words.indices.dropFirst(index).first { words[$0].pauses }
        return pause.map { $0 + 1 } ?? words.count
    }

    // ADR 0020 D3
    func headsClause(at index: Int) -> Bool {
        guard index > lead else { return true }
        let before = lead..<index
        let last = words[index - 1]
        guard !holds(SaidLexicon.hedges, in: before),
            !SaidLexicon.subordinators.contains(last.text),
            last.pauses || ["and", "but", "so", "then"].contains(last.text),
            !holds(SaidLexicon.reporting, in: max(lead, index - 3)..<index),
            !holds(SaidLexicon.quoting, in: before)
        else { return false }
        return switch self[lead] {
        case "unless", "whether": false
        case "if": last.pauses
        default: true
        }
    }

    // ADR 0020 D3
    static func plainForm(of verb: String) -> String {
        let base = String(verb.dropLast(3))
        let forms = [base, base + "e", String(base.dropLast())]
        return forms.first {
            SaidLexicon.states.contains($0) || SaidLexicon.talking.contains($0)
                || SaidLexicon.choosing.contains($0) || SaidLexicon.sending.contains($0)
        } ?? base
    }
}

// ADR 0020 D2
extension SaidSentence {
    private static let stops: Set<Character> = [".", "?", "!", "\u{2026}"]
    private static let closers: Set<Character> = ["\"", "'", ")", "]", "\u{201D}", "\u{2019}"]
    private static let pauses: Set<Character> = [",", ";", ":"]
    private static let abbreviations: Set<String> = [
        "mr.", "mrs.", "ms.", "dr.", "prof.", "st.", "jr.", "sr.", "vs.", "e.g.", "i.e.",
    ]
    private static let endings = [
        ("'ll", "will"), ("'re", "are"), ("'m", "am"), ("'ve", "have"), ("'d", "would"),
        ("'s", "'s"),
    ]
    private static let contractions = [
        "gonna": ["going", "to"], "wanna": ["want", "to"], "gotta": ["got", "to"],
        "dunno": ["do", "not", "know"], "cannot": ["can", "not"], "can't": ["can", "not"],
        "won't": ["will", "not"], "shan't": ["shall", "not"], "ain't": ["is", "not"],
        "let's": ["let", "us"], "lets": ["let", "us"], "lemme": ["let", "me"],
    ]

    static func all(in text: String) -> [SaidSentence] {
        var sentences: [SaidSentence] = []
        var start = text.startIndex
        var index = text.startIndex
        func close(at end: String.Index) {
            let line = text[start..<end]
            guard let first = line.firstIndex(where: { !$0.isWhitespace }),
                let last = line.lastIndex(where: { !$0.isWhitespace })
            else { return }
            sentences.append(SaidSentence(first..<text.index(after: last), of: text))
        }
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if character.isNewline {
                close(at: index)
                start = next
                index = next
            } else if stops.contains(character) {
                index =
                    text[next...].firstIndex { !stops.contains($0) && !closers.contains($0) }
                    ?? text.endIndex
                if endsSentence(character, in: text[start..<index], before: text[index...]) {
                    close(at: index)
                    start = index
                }
            } else {
                index = next
            }
        }
        close(at: text.endIndex)
        return sentences
    }

    private static func endsSentence(
        _ stop: Character, in line: Substring, before rest: Substring
    ) -> Bool {
        guard let after = rest.first else { return true }
        guard after.isWhitespace else { return false }
        if stop == ".", rest.first(where: { !$0.isWhitespace })?.isLowercase == true {
            return false
        }
        let last = line.lastIndex(where: \.isWhitespace).map { line[line.index(after: $0)...] }
        return !abbreviations.contains((last ?? line).lowercased())
    }

    private static func words(in line: Substring) -> [Word] {
        var words: [Word] = []
        for token in line.split(whereSeparator: \.isWhitespace) {
            guard let first = token.firstIndex(where: isWordy),
                let last = token.lastIndex(where: isWordy)
            else {
                if let mark = token.first, pauses.contains(mark) || mark == "-", !words.isEmpty {
                    words[words.count - 1].pauses = true
                }
                continue
            }
            let parts = apart(
                String(token[first...last].lowercased().map { $0 == "\u{2019}" ? "'" : $0 }))
            let pausesAfter = token[last...].dropFirst().contains(where: pauses.contains)
            for (place, part) in parts.enumerated() {
                words.append(
                    Word(
                        text: part, start: first, isCapitalized: token[first].isUppercase,
                        pauses: pausesAfter && place == parts.count - 1))
            }
        }
        return words
    }

    private static func isWordy(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    private static func apart(_ word: String) -> [String] {
        if let parts = contractions[word] { return parts }
        guard word.contains("'") else { return [word] }
        if word.hasSuffix("n't"), word.count > 3 { return [String(word.dropLast(3)), "not"] }
        for (ending, full) in endings where word.hasSuffix(ending) && word.count > ending.count {
            return [String(word.dropLast(ending.count)), full]
        }
        return [word]
    }

    private static func withoutStumbles(_ spoken: [Word]) -> [Word] {
        var kept: [Word] = []
        for word in spoken {
            if word.text != "like", SaidLexicon.fillers.contains(word.text) {
                if word.pauses, !kept.isEmpty { kept[kept.count - 1].pauses = true }
            } else if let last = kept.last, last.text == word.text, !last.pauses {
                kept[kept.count - 1] = word
            } else {
                kept.append(word)
            }
        }
        var index = 0
        while index + 3 < kept.count {
            if kept[index].text == kept[index + 2].text,
                kept[index + 1].text == kept[index + 3].text
            {
                kept.removeSubrange(index..<index + 2)
            } else {
                index += 1
            }
        }
        return kept
    }

    private static func opening(
        of words: [Word]
    ) -> (lead: Int, concludes: Bool, agrees: Bool) {
        var lead = 0
        var concludes = false
        var agrees = false
        while lead < words.count {
            let rest = words[lead...].map(\.text)
            if let phrase = SaidLexicon.openingPhrases.first(where: { rest.starts(with: $0) }) {
                lead += phrase.count
                continue
            }
            guard SaidLexicon.openers.contains(rest[0]) else { break }
            concludes = concludes || rest[0] == "so" || rest[0] == "then"
            agrees = agrees || SaidLexicon.assents.contains(rest[0])
            lead += 1
        }
        return (lead, concludes, agrees)
    }
}
