import AwaazCore
import Foundation

// ADR 0008 D119
/// The deterministic shaping pass: spoken inline commands in every mode, then, outside raw mode, replacements and snippet expansion.
public struct Shaper: Sendable, Equatable {
    private let rules: [Rule]

    /// Creates a shaper; an all lowercase written form follows the spoken word's case, other forms and every snippet go in verbatim.
    public init(replacements: [Replacement], snippets: [Snippet]) {
        let all: [Rule] =
            replacements.compactMap {
                Rule(
                    trigger: $0.spoken, text: $0.written,
                    adaptsCase: $0.written == $0.written.lowercased(), origin: .replacement($0))
            }
            + snippets.compactMap {
                Rule(
                    trigger: $0.trigger, text: $0.text, adaptsCase: false, origin: .snippet($0))
            }
        // ADR 0008 D80
        rules = all.enumerated().sorted {
            ($1.element.pattern.count, $1.element.length, $0.offset)
                < ($0.element.pattern.count, $0.element.length, $1.offset)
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
        mode == .dictate && DictionaryMatcher.applies(to: locale)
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
        Self.expanded(transcript, using: rules).text
    }

    // ADR 0009 D203
    static func pieces(heardBy spoken: String) -> [String] {
        guard let rule = Rule(trigger: spoken, text: "", adaptsCase: false, origin: .heard)
        else { return [] }
        return rule.pattern
            .filter { $0.contains(where: \.isLetterOrNumber) && $0.utf8.allSatisfy { $0 < 0x80 } }
            .flatMap { $0.split(separator: "k").map(String.init) }
    }

    private static func expanded(_ text: ShapedText, using rules: [Rule]) -> ShapedText {
        guard !rules.isEmpty else { return text }
        return text.passed(through: expanded(text.text, using: rules).pieces)
    }

    private static func expanded(_ transcript: String, using rules: [Rule]) -> ShapedPieces {
        let tokens = TextToken.tokenize(transcript[...])
        var output = ShapedPieces()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            guard token.isWord,
                let (rule, end, possessive) = match(at: index, in: tokens, using: rules)
            else {
                output.copy(token.text, at: token.range.lowerBound)
                index += 1
                continue
            }
            let written = rule.text(replacing: tokens[index...end], possessive: possessive)
            output.write(
                possessive ? written + tokens[end].text.suffix(2) : written,
                over: token.range.lowerBound..<tokens[end].range.upperBound, origin: rule.origin)
            index = end + 1
            guard rule.text.isEmpty else { continue }
            if index < tokens.count, tokens[index].text.allSatisfy(\.isWhitespace) {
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
            let end = start + rule.pattern.count - 1
            guard end < tokens.count,
                zip(tokens[start..<end], rule.pattern).allSatisfy({ $0.normalized == $1 })
            else { continue }
            let heard = tokens[end].normalized
            let word = rule.pattern[rule.pattern.count - 1]
            if heard == word { return (rule, end, false) }
            // ADR 0008 D83
            if !rule.text.isEmpty, heard == word + "'s" { return (rule, end, true) }
        }
        return nil
    }

    private struct Rule: Sendable, Equatable {
        // ADR 0008 D84
        let pattern: [String]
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
            pattern = tokens[first...last].map(\.normalized)
            length = tokens[first...last].filter(\.isWord).reduce(0) { $0 + $1.normalized.count }
            self.text = text
            self.adaptsCase = adaptsCase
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
