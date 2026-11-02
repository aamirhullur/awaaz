import AwaazCore
import Foundation

/// The deterministic shaping pass: the spoken inline commands in every mode, then, outside raw
/// mode, whole-word, case-insensitive replacements and snippet expansion, longest trigger first,
/// with the punctuation around a trigger kept.
public struct Shaper: Sendable, Equatable {
    private let rules: [Rule]

    /// Creates a shaper. A replacement whose written form is all lowercase follows the spoken
    /// word's capitalization; any other written form and every snippet are inserted verbatim.
    public init(replacements: [Replacement], snippets: [Snippet]) {
        let fromReplacements = replacements.compactMap { replacement in
            Rule(
                trigger: replacement.spoken,
                text: replacement.written,
                adaptsCase: replacement.written == replacement.written.lowercased(),
                origin: .replacement(replacement))
        }
        let fromSnippets = snippets.compactMap { snippet in
            Rule(
                trigger: snippet.trigger, text: snippet.text, adaptsCase: false,
                origin: .snippet(snippet))
        }
        // Longest trigger first: more words, then more characters. Ties keep definition
        // order, so a replacement beats a snippet with the same trigger.
        rules = (fromReplacements + fromSnippets).enumerated()
            .sorted { lhs, rhs in
                if lhs.element.words.count != rhs.element.words.count {
                    return lhs.element.words.count > rhs.element.words.count
                }
                if lhs.element.length != rhs.element.length {
                    return lhs.element.length > rhs.element.length
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// Applies the spoken commands, then every rule once, left to right, and returns the shaped
    /// text. Raw mode gets the commands only: its text is otherwise pasted as heard.
    public func shape(_ transcript: String, mode: TakeMode) -> String {
        let commanded = SpokenCommands.apply(transcript)
        return mode == .raw ? commanded : expand(commanded)
    }

    /// `shape(_:mode:)` as a pass over shaped text, so the result keeps where every part of it
    /// came from: the words a replacement or snippet wrote are one span over the words it
    /// matched, and the line breaks a spoken command put in are one span over the command.
    public func shape(_ text: ShapedText, mode: TakeMode) -> ShapedText {
        let commanded = SpokenCommands.apply(text)
        guard mode != .raw, !rules.isEmpty else { return commanded }
        return commanded.passed(through: expanded(commanded.text).pieces)
    }

    /// The text a take pastes, with where every part of it came from: `transcript` as the engine
    /// heard it, with the dictionary's words put in by `dictionary` when the take has one, then
    /// shaped. Its text is what `dictionary.correct` then `shape(_:mode:)` give.
    public func shapedWithProvenance(
        _ transcript: String, mode: TakeMode, dictionary: DictionaryMatcher?
    ) -> ShapedText {
        let heard = ShapedText(heard: transcript)
        return shape(dictionary?.correct(heard) ?? heard, mode: mode)
    }

    /// Applies every replacement and snippet once, left to right.
    func expand(_ transcript: String) -> String {
        guard !rules.isEmpty else { return transcript }
        return expanded(transcript).text
    }

    /// `expand(_:)`, with what each rule wrote over and which rule wrote it.
    private func expanded(_ transcript: String) -> ShapedPieces {
        let tokens = TextToken.tokenize(transcript[...])
        var offsets = [0]
        for token in tokens {
            offsets.append(offsets[offsets.count - 1] + token.text.utf16.count)
        }
        var output = ShapedPieces()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            guard token.isWord, let (rule, end, possessive) = match(at: index, in: tokens) else {
                output.copy(token.text, at: offsets[index])
                index += 1
                continue
            }
            let written = rule.text(replacing: tokens[index...end], possessive: possessive)
            output.write(
                possessive ? written + tokens[end].text.suffix(2) : written,
                over: offsets[index]..<offsets[end + 1], origin: rule.origin)
            index = end + 1
            guard rule.text.isEmpty else { continue }
            // A removed word takes one neighbouring run of whitespace with it.
            if index < tokens.count, !tokens[index].isWord,
                tokens[index].text.allSatisfy(\.isWhitespace)
            {
                index += 1
            } else if let last = output.text.last, last.isWhitespace {
                output.removeLast()
            }
        }
        return output
    }

    /// The highest priority rule whose trigger starts at `start`, with the index of its last token
    /// and whether that token is the trigger's last word with "'s" on it. The engine writes "ML's"
    /// as one word, so a replacement for "ML" has to see through the possessive.
    private func match(
        at start: Int, in tokens: [TextToken]
    ) -> (rule: Rule, end: Int, possessive: Bool)? {
        for rule in rules {
            var index = start
            var matched = true
            var possessive = false
            for (position, word) in rule.words.enumerated() {
                if position > 0 {
                    guard index < tokens.count, !tokens[index].isWord,
                        TextToken.normalize(tokens[index].text) == rule.separators[position - 1]
                    else {
                        matched = false
                        break
                    }
                    index += 1
                }
                guard index < tokens.count, tokens[index].isWord else {
                    matched = false
                    break
                }
                let heard = tokens[index].text.lowercased()
                if heard != word {
                    // A removed word has nothing to own the "'s".
                    guard position == rule.words.count - 1, !rule.text.isEmpty,
                        heard == word + "'s"
                    else {
                        matched = false
                        break
                    }
                    possessive = true
                }
                index += 1
            }
            if matched { return (rule, index - 1, possessive) }
        }
        return nil
    }

    /// One trigger to match and the text that replaces it.
    private struct Rule: Sendable, Equatable {
        /// The trigger's words, lowercased.
        let words: [String]
        /// The normalized separators between consecutive trigger words; one fewer than words.
        let separators: [String]
        let text: String
        let adaptsCase: Bool
        let length: Int
        /// The replacement or snippet the rule came from, for where shaped text came from.
        let origin: ShapedSpan.Origin

        /// Nil when the trigger holds no word at all.
        init?(trigger: String, text: String, adaptsCase: Bool, origin: ShapedSpan.Origin) {
            let tokens = TextToken.tokenize(trigger[...])
            guard let first = tokens.firstIndex(where: \.isWord),
                let last = tokens.lastIndex(where: \.isWord)
            else { return nil }
            var words: [String] = []
            var separators: [String] = []
            // Tokens alternate between words and separators, so exactly one separator sits
            // between consecutive words.
            for token in tokens[first...last] {
                if token.isWord {
                    words.append(token.text.lowercased())
                } else {
                    separators.append(TextToken.normalize(token.text))
                }
            }
            self.words = words
            self.separators = separators
            self.text = text
            self.adaptsCase = adaptsCase
            self.length = words.reduce(0) { $0 + $1.count }
            self.origin = origin
        }

        /// The text for `matched`, following its capitalization when the rule adapts case: all
        /// caps stays all caps and a capitalized first word capitalizes the replacement. The "'s"
        /// of a `possessive` match does not count, so "ATON's" is all caps.
        func text(replacing matched: ArraySlice<TextToken>, possessive: Bool) -> String {
            guard adaptsCase else { return text }
            var letters = matched.flatMap { $0.text.filter(\.isLetter) }
            if possessive { letters.removeLast() }
            guard let first = letters.first, first.isUppercase else { return text }
            if letters.count > 1, letters.allSatisfy(\.isUppercase) {
                return text.uppercased()
            }
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }
}
