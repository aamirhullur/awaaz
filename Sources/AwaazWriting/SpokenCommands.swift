import AwaazCore

// ADR 0008 D121
/// The spoken inline commands, applied left to right before anything else touches the text.
public enum SpokenCommands {
    /// Applies every command in `text`, left to right, and returns the result.
    public static func apply(_ text: String) -> String {
        String(applied(text).characters)
    }

    static func apply(_ text: ShapedText) -> ShapedText {
        let output = applied(text.text)
        var pieces = ShapedPieces()
        var inserted: (text: String, over: Range<Int>)?
        for (character, source) in zip(output.characters, output.sources) {
            switch source {
            case .copied(let offset):
                if let run = inserted {
                    pieces.write(run.text, over: run.over, origin: .command)
                    inserted = nil
                }
                pieces.copy(Substring(String(character)), at: offset)
            case .inserted(let range):
                // ADR 0008 D86
                if let run = inserted, run.over == range {
                    inserted = (run.text + String(character), range)
                } else {
                    if let run = inserted {
                        pieces.write(run.text, over: run.over, origin: .command)
                    }
                    inserted = (String(character), range)
                }
            }
        }
        if let run = inserted {
            pieces.write(run.text, over: run.over, origin: .command)
        }
        return text.passed(through: pieces.pieces)
    }

    // ADR 0019 D6
    package static func untouchedOffsets(in text: String) -> Set<Int> {
        var offsets = Set<Int>()
        for source in applied(text).sources {
            if case .copied(let offset) = source { offsets.insert(offset) }
        }
        return offsets
    }

    // ADR 0019 D6
    package static func commands(in text: String) -> [String] {
        applied(text).commands
    }

    private static func applied(_ text: String) -> Output {
        var output = Output()
        var index = text.startIndex
        var offset = 0
        func move(to next: String.Index) {
            offset += text.utf16.distance(from: index, to: next)
            index = next
        }
        while index < text.endIndex {
            guard let (command, end) = match(in: text, at: index) else {
                output.append(text[index], from: .copied(offset))
                move(to: text.index(after: index))
                continue
            }
            let spoken = offset..<(offset + text.utf16.distance(from: index, to: end))
            switch command {
            case .newLine, .newParagraph:
                output.commands.append("\(command)")
                trimTrailingSpaces(of: &output)
                for _ in 0..<(command == .newLine ? 1 : 2) {
                    output.append("\n", from: .inserted(spoken))
                }
                move(to: skipWhitespace(in: text, from: end))
            case .scratchThat:
                let before = output.characters
                scratchLastSentence(of: &output)
                output.commands.append(
                    "\(command): " + String(before[output.characters.count...]))
                // ADR 0008 D87
                move(
                    to: output.characters.isEmpty || output.characters.last == "\n"
                        ? skipWhitespace(in: text, from: end) : end)
            }
        }
        return output
    }

    private struct Output {
        enum Source {
            // ADR 0008 D88
            case copied(Int)
            case inserted(Range<Int>)
        }

        private(set) var characters: [Character] = []
        private(set) var sources: [Source] = []
        var commands: [String] = []

        mutating func append(_ character: Character, from source: Source) {
            characters.append(character)
            sources.append(source)
        }

        mutating func removeLast() {
            characters.removeLast()
            sources.removeLast()
        }

        mutating func keep(_ count: Int) {
            characters.removeSubrange(count...)
            sources.removeSubrange(count...)
        }
    }

    // ADR 0008 D144
    static let phrases: [[String]] = Command.allCases.flatMap(\.spellings)

    private enum Command: CaseIterable {
        case newParagraph
        case newLine
        case scratchThat

        var spellings: [[String]] {
            switch self {
            case .newParagraph: [["new", "paragraph"]]
            case .newLine: [["new", "line"], ["newline"]]
            case .scratchThat: [["scratch", "that"]]
            }
        }
    }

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
        guard text[start].isLetter else { return nil }
        if start > text.startIndex {
            let previous = text[text.index(before: start)]
            guard !previous.isLetter, !previous.isNumber else { return nil }
        }
        for command in Command.allCases {
            for spelling in command.spellings {
                if let wordsEnd = matchWords(spelling, in: text, at: start),
                    let end = commandEnd(in: text, after: wordsEnd)
                {
                    return (command, end)
                }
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
        guard wordsEnd < text.endIndex else { return wordsEnd }
        let next = text[wordsEnd]
        if trailingPunctuation.contains(next) {
            var end = wordsEnd
            while end < text.endIndex, trailingPunctuation.contains(text[end]) {
                end = text.index(after: end)
            }
            return end
        }
        guard next.isWhitespace else { return nil }
        let following = skipWhitespace(in: text, from: wordsEnd)
        guard following == text.endIndex || text[following].isUppercase else { return nil }
        return wordsEnd
    }

    private static func scratchLastSentence(of output: inout Output) {
        while let last = output.characters.last, last.isWhitespace {
            output.removeLast()
        }
        while let last = output.characters.last, sentencePunctuation.contains(last) {
            output.removeLast()
        }
        output.keep(endOfLastSentence(in: output.characters))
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

    private static func trimTrailingSpaces(of output: inout Output) {
        while let last = output.characters.last, last == " " || last == "\t" {
            output.removeLast()
        }
    }

    private static func skipWhitespace(in text: String, from start: String.Index) -> String.Index {
        text[start...].firstIndex { !$0.isWhitespace } ?? text.endIndex
    }
}
