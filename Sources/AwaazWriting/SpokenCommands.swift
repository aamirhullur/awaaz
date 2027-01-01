import AwaazCore

// ADR 0008 D121
/// The spoken inline commands, applied left to right before anything else touches the text.
public enum SpokenCommands {
    /// Applies every command in `text`, left to right, and returns the result.
    public static func apply(_ text: String) -> String {
        String(applied(text).letters.map(\.character))
    }

    static func apply(_ text: ShapedText) -> ShapedText {
        var pieces = ShapedPieces()
        for letter in applied(text.text).letters {
            let character = String(letter.character)
            switch letter.source {
            case .copied(let offset): pieces.copy(character[...], at: offset)
            case .inserted(let range): pieces.write(character, over: range, origin: .command)
            }
        }
        return text.passed(through: pieces.pieces)
    }

    // ADR 0019 D6
    package static func untouchedOffsets(in text: String) -> Set<Int> {
        Set(
            applied(text).letters.compactMap { letter -> Int? in
                guard case .copied(let offset) = letter.source else { return nil }
                return offset
            })
    }

    // ADR 0019 D6
    package static func commands(in text: String) -> [String] {
        applied(text).commands
    }

    private static func applied(_ text: String) -> (letters: [Letter], commands: [String]) {
        var letters: [Letter] = []
        var commands: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            let offset = index.utf16Offset(in: text)
            guard let (command, end) = match(in: text, at: index) else {
                letters.append(Letter(character: text[index], source: .copied(offset)))
                index = text.index(after: index)
                continue
            }
            switch command {
            case .newLine, .newParagraph:
                commands.append("\(command)")
                trimEnd(of: &letters) { $0 == " " || $0 == "\t" }
                let spoken = offset..<end.utf16Offset(in: text)
                for _ in 0..<(command == .newLine ? 1 : 2) {
                    letters.append(Letter(character: "\n", source: .inserted(spoken)))
                }
                index = skipWhitespace(in: text, from: end)
            case .scratchThat:
                let before = letters.map(\.character)
                scratchLastSentence(of: &letters)
                commands.append("\(command): " + String(before[letters.count...]))
                // ADR 0008 D87
                let isLineStart = letters.last.map { $0.character == "\n" } ?? true
                index = isLineStart ? skipWhitespace(in: text, from: end) : end
            }
        }
        return (letters, commands)
    }

    private struct Letter {
        enum Source {
            // ADR 0008 D88
            case copied(Int)
            case inserted(Range<Int>)
        }

        let character: Character
        let source: Source
    }

    private enum Command {
        case newParagraph
        case newLine
        case scratchThat
    }

    private static let spellings: [(words: [String], command: Command)] = [
        (["new", "paragraph"], .newParagraph), (["new", "line"], .newLine),
        (["newline"], .newLine), (["scratch", "that"], .scratchThat),
    ]

    // ADR 0008 D144
    static let phrases: [[String]] = spellings.map { $0.words }

    // ADR 0008 D89
    private static let trailingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?"]
    // ADR 0008 D90
    private static let sentencePunctuation: Set<Character> = [".", "?", "!"]
    private static let closers: Set<Character> = [
        "\"", "'", ")", "]", "\u{2019}", "\u{201D}",
    ]
    // ADR 0008 D90
    private static let neverLast: Set<String> = [
        "dr", "mr", "mrs", "ms", "mx", "prof", "vs", "e.g", "i.e",
    ]

    private static func match(
        in text: String, at start: String.Index
    ) -> (Command, end: String.Index)? {
        guard text[start].isLetter,
            start == text.startIndex || !text[text.index(before: start)].isLetterOrNumber
        else { return nil }
        for (words, command) in spellings {
            if let wordsEnd = matchWords(words, in: text, at: start),
                let end = commandEnd(in: text, after: wordsEnd)
            {
                return (command, end)
            }
        }
        return nil
    }

    private static func matchWords(
        _ words: [String], in text: String, at start: String.Index
    ) -> String.Index? {
        var index = start
        for (position, word) in words.enumerated() {
            if position > 0 {
                guard index < text.endIndex, text[index].isWhitespace else { return nil }
                index = skipWhitespace(in: text, from: index)
            }
            for letter in word {
                guard index < text.endIndex, text[index].lowercased() == String(letter) else {
                    return nil
                }
                index = text.index(after: index)
            }
        }
        return index
    }

    // ADR 0008 D91
    private static func commandEnd(in text: String, after wordsEnd: String.Index) -> String.Index? {
        let rest = text[wordsEnd...]
        guard let next = rest.first else { return wordsEnd }
        if trailingPunctuation.contains(next) {
            return rest.firstIndex { !trailingPunctuation.contains($0) } ?? text.endIndex
        }
        guard next.isWhitespace else { return nil }
        let following = rest.first { !$0.isWhitespace }
        return following?.isUppercase != false ? wordsEnd : nil
    }

    private static func scratchLastSentence(of letters: inout [Letter]) {
        trimEnd(of: &letters, while: \.isWhitespace)
        trimEnd(of: &letters, while: sentencePunctuation.contains)
        letters.removeSubrange(endOfLastSentence(in: letters.map(\.character))...)
    }

    private static func endOfLastSentence(in text: [Character]) -> Int {
        for index in text.indices.reversed() {
            if text[index] == "\n" { return index + 1 }
            if let end = sentenceEnd(at: index, in: text) { return end }
        }
        return 0
    }

    // ADR 0008 D90
    private static func sentenceEnd(at mark: Int, in text: [Character]) -> Int? {
        guard sentencePunctuation.contains(text[mark]) else { return nil }
        let after = text[(mark + 1)...]
        let end = after.firstIndex { !closers.contains($0) } ?? text.endIndex
        guard end < text.endIndex, text[end].isWhitespace else { return nil }
        guard text[mark] == "." else { return end }
        let word = String(text[..<mark].reversed().prefix { $0.isLetter || $0 == "." }.reversed())
            .lowercased()
        if neverLast.contains(word) { return nil }
        guard word == "etc" || isInitials(word) else { return end }
        let next = text[end...].drop { $0.isWhitespace }.prefix { !$0.isWhitespace }
        let goesOn = next.first?.isLowercase == true && !next.contains { $0.isUppercase }
        return goesOn ? nil : end
    }

    private static func isInitials(_ word: String) -> Bool {
        let letters = word.split(separator: ".", omittingEmptySubsequences: false)
        return letters.count > 1 && letters.allSatisfy { $0.count == 1 }
    }

    private static func trimEnd(of letters: inout [Letter], while trims: (Character) -> Bool) {
        while let last = letters.last, trims(last.character) { letters.removeLast() }
    }

    private static func skipWhitespace(in text: String, from start: String.Index) -> String.Index {
        text[start...].firstIndex { !$0.isWhitespace } ?? text.endIndex
    }
}
