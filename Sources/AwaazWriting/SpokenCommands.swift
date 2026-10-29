import AwaazCore

/// The spoken inline commands, applied left to right before anything else touches the text:
/// "new line" (or "newline") becomes a newline, "new paragraph" a blank line, and "scratch that"
/// removes the sentence before it. Case-insensitive. A command is a whole phrase: it follows the
/// start of the text or a character that is not a letter or digit, and is followed by the end of
/// the text, by punctuation the transcriber added (dropped with the command), or by whitespace
/// then a capital or the end of the text, so "scratch that idea" and "a new line of code" stay
/// as spoken.
public enum SpokenCommands {
    /// Applies every command in `text`, left to right, and returns the result.
    public static func apply(_ text: String) -> String {
        String(applied(text).characters)
    }

    /// `text` with every command applied, as a pass over shaped text: what is kept is copied,
    /// and the line breaks a command puts in are written over the command's words.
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
                // A blank line is two line breaks put in by one command: one span.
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

    /// Every command in `text` applied, each character of the result with where it came from.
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
                trimTrailingSpaces(of: &output)
                for _ in 0..<(command == .newLine ? 1 : 2) {
                    output.append("\n", from: .inserted(spoken))
                }
                move(to: skipWhitespace(in: text, from: end))
            case .scratchThat:
                scratchLastSentence(of: &output)
                // The whitespace after the command separates what is left from what follows,
                // unless nothing is left on the line.
                move(
                    to: output.characters.isEmpty || output.characters.last == "\n"
                        ? skipWhitespace(in: text, from: end) : end)
            }
        }
        return output
    }

    /// The text the commands leave, a character at a time, with where each came from.
    private struct Output {
        enum Source {
            /// Copied from the input, this many UTF-16 code units in.
            case copied(Int)
            /// Put in by the command spoken in this range of the input.
            case inserted(Range<Int>)
        }

        private(set) var characters: [Character] = []
        private(set) var sources: [Source] = []

        mutating func append(_ character: Character, from source: Source) {
            characters.append(character)
            sources.append(source)
        }

        mutating func removeLast() {
            characters.removeLast()
            sources.removeLast()
        }

        /// Keeps the first `count` characters and drops the rest.
        mutating func keep(_ count: Int) {
            characters.removeSubrange(count...)
            sources.removeSubrange(count...)
        }
    }

    private enum Command: CaseIterable {
        case newParagraph
        case newLine
        case scratchThat

        /// The ways to say it, each a list of lowercase words separated by whitespace.
        var spellings: [[String]] {
            switch self {
            case .newParagraph: [["new", "paragraph"]]
            case .newLine: [["new", "line"], ["newline"]]
            case .scratchThat: [["scratch", "that"]]
            }
        }
    }

    /// What the transcriber puts after a command that is dropped with it.
    private static let trailingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?"]
    /// What ends a sentence in the text; "scratch that" removes back to the last one.
    private static let sentencePunctuation: Set<Character> = [".", "?", "!"]

    /// The command that starts at `start`, with the index just past it and any punctuation the
    /// transcriber put after it.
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

    /// The index just past `words` spoken from `start`, whitespace between them, or nil.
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

    /// Where a command whose words end at `wordsEnd` ends, or nil when what follows makes the
    /// words part of a longer phrase.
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

    /// Removes the last sentence of `output`: its own ending punctuation, then back to the
    /// previous sentence end or the start, with the whitespace between.
    private static func scratchLastSentence(of output: inout Output) {
        while let last = output.characters.last, last.isWhitespace {
            output.removeLast()
        }
        while let last = output.characters.last, sentencePunctuation.contains(last) {
            output.removeLast()
        }
        if let end = output.characters.lastIndex(where: {
            $0 == "\n" || sentencePunctuation.contains($0)
        }) {
            output.keep(end + 1)
        } else {
            output.keep(0)
        }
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
