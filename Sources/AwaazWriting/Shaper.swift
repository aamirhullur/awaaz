import AwaazCore
import Foundation

// ADR 0008 D119
/// The deterministic shaping pass: spoken inline commands in every mode, then, outside raw mode, replacements and snippet expansion.
public struct Shaper: Sendable, Equatable {
    private let rules: [Rule]

    /// Creates a shaper; an all lowercase written form follows the spoken word's case, other forms and every snippet go in verbatim.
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
        // ADR 0008 D80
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

    // ADR 0008 D118
    /// Applies the spoken commands, then every rule once, left to right, and returns the shaped text.
    public func shape(_ transcript: String, mode: TakeMode) -> String {
        let commanded = SpokenCommands.apply(transcript)
        return mode == .raw ? commanded : expand(commanded)
    }

    // ADR 0008 D117
    /// `shape(_:mode:)` as a pass over shaped text, so the result keeps where every part of it came from.
    public func shape(_ text: ShapedText, mode: TakeMode) -> ShapedText {
        let commanded = SpokenCommands.apply(text)
        return mode == .raw ? commanded : Self.expanded(commanded, using: rules)
    }

    // ADR 0008 D116
    /// The text a take pastes, with where every part of it came from.
    public func shapedWithProvenance(
        _ transcript: String, mode: TakeMode, locale: Locale, dictionary: DictionaryMatcher?
    ) -> ShapedText {
        shapedWithProvenance(
            cleaned: Self.cleaned(transcript, mode: mode, locale: locale), mode: mode,
            dictionary: dictionary)
    }

    // ADR 0008 D143
    /// Whether a take in `mode` and `locale` gets spoken cleanup, and with it the cut tagger.
    public static func cleans(_ mode: TakeMode, in locale: Locale) -> Bool {
        mode == .dictate && SpokenCleanup.applies(to: locale)
    }

    // ADR 0019 D12
    /// The heard words with spoken cleanup when the take gets it: the text the cut tagger reads.
    public static func cleaned(_ transcript: String, mode: TakeMode, locale: Locale) -> ShapedText {
        let heard = ShapedText(heard: transcript)
        return cleans(mode, in: locale) ? SpokenCleanup.apply(heard) : heard
    }

    // ADR 0019 D12
    /// The text a take pastes from words already cleaned and cut: the dictionary, then the shaping.
    public func shapedWithProvenance(
        cleaned: ShapedText, mode: TakeMode, dictionary: DictionaryMatcher?
    ) -> ShapedText {
        shape(dictionary?.correct(cleaned) ?? cleaned, mode: mode)
    }

    // ADR 0008 D124
    /// A meeting line, with where every part of it came from: the dictionary's words, then replacements, and never a spoken command or a snippet.
    public func shapedLine(_ transcript: String, dictionary: DictionaryMatcher?) -> ShapedText {
        let heard = ShapedText(heard: transcript)
        let corrected = dictionary?.correct(heard) ?? heard
        return Self.expanded(corrected, using: rules.filter(\.isReplacement))
    }

    // ADR 0008 D81
    func expand(_ transcript: String) -> String {
        guard !rules.isEmpty else { return transcript }
        return Self.expanded(transcript, using: rules).text
    }

    // ADR 0009 D203
    /// Pieces that every text a rule for `spoken` changes holds, each in either case of its ASCII letters; none when no piece is certain.
    static func pieces(heardBy spoken: String) -> [String] {
        guard let rule = Rule(trigger: spoken, text: "", adaptsCase: false, origin: .heard)
        else { return [] }
        return rule.words.filter { $0.utf8.allSatisfy { $0 < 0x80 } }
            .flatMap { $0.split(separator: "k").map(String.init) }
    }

    private static func expanded(_ text: ShapedText, using rules: [Rule]) -> ShapedText {
        guard !rules.isEmpty else { return text }
        return text.passed(through: expanded(text.text, using: rules).pieces)
    }

    private static func expanded(_ transcript: String, using rules: [Rule]) -> ShapedPieces {
        let tokens = TextToken.tokenize(transcript[...])
        var offsets = [0]
        for token in tokens {
            offsets.append(offsets[offsets.count - 1] + token.text.utf16.count)
        }
        var output = ShapedPieces()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            guard token.isWord,
                let (rule, end, possessive) = match(at: index, in: tokens, using: rules)
            else {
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

    // ADR 0008 D82
    private static func match(
        at start: Int, in tokens: [TextToken], using rules: [Rule]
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
                    // ADR 0008 D83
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

    private struct Rule: Sendable, Equatable {
        let words: [String]
        let separators: [String]
        let text: String
        let adaptsCase: Bool
        let length: Int
        let origin: ShapedSpan.Origin

        var isReplacement: Bool {
            if case .replacement = origin { true } else { false }
        }

        init?(trigger: String, text: String, adaptsCase: Bool, origin: ShapedSpan.Origin) {
            let tokens = TextToken.tokenize(trigger[...])
            guard let first = tokens.firstIndex(where: \.isWord),
                let last = tokens.lastIndex(where: \.isWord)
            else { return nil }
            var words: [String] = []
            var separators: [String] = []
            // ADR 0008 D84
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

        // ADR 0008 D85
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
