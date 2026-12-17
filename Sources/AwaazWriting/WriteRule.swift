import AwaazCore
import Foundation

// ADR 0008 D134
/// Every threshold the guards use, in one value so they can be re-tuned together.
public struct WriterLimits: Sendable, Equatable {
    /// Text the writer works on that is longer than this, in UTF-8 bytes, skips the writer.
    public var maxInputBytes: Int
    /// The time budget for an empty input.
    public var baseBudget: Duration
    /// The time budget added for each UTF-8 byte of input.
    public var budgetPerByte: Duration
    /// The longest time budget, whatever the input's length.
    public var maxBudget: Duration
    /// A write longer than this many times the input's characters, plus `lengthSlack`, is rejected.
    public var lengthRatio: Double
    /// Characters a write may add beyond `lengthRatio`, so short takes can gain punctuation.
    public var lengthSlack: Int
    /// The share of content words a cleanup must keep from the input, and take only from it.
    public var minSharedWords: Double

    /// Claude Desktop's Quick Write cleanup guards, and Hex's word-overlap floor.
    public static let standard = WriterLimits(
        maxInputBytes: 5120, baseBudget: .milliseconds(4000), budgetPerByte: .milliseconds(4),
        maxBudget: .milliseconds(9000), lengthRatio: 1.25, lengthSlack: 10, minSharedWords: 0.5)

    /// Creates limits.
    public init(
        maxInputBytes: Int, baseBudget: Duration, budgetPerByte: Duration, maxBudget: Duration,
        lengthRatio: Double, lengthSlack: Int, minSharedWords: Double
    ) {
        self.maxInputBytes = maxInputBytes
        self.baseBudget = baseBudget
        self.budgetPerByte = budgetPerByte
        self.maxBudget = maxBudget
        self.lengthRatio = lengthRatio
        self.lengthSlack = lengthSlack
        self.minSharedWords = minSharedWords
    }

    /// How long the writer gets for an input of `bytes` UTF-8 bytes.
    public func budget(forBytes bytes: Int) -> Duration {
        min(baseBudget + budgetPerByte * bytes, maxBudget)
    }
}

// ADR 0008 D135
enum ProtectedTokens {
    static let negations: Set<String> = [
        "not", "no", "never", "none", "nobody", "nothing", "nowhere", "neither", "nor", "without",
        "cannot",
    ]

    static func numbers(in text: String) -> [String] {
        let listMarker = /^[ \t]*\d+[.)][ \t]/.anchorsMatchLineEndings()
        return text.replacing(listMarker, with: "").matches(of: /\d+/).map { String($0.output) }
    }

    static func isNegation(_ word: String) -> Bool {
        negations.contains(word) || word.hasSuffix("n't")
    }

    static func negationCount(in text: String) -> Int {
        words(in: text).count(where: isNegation)
    }

    static func negatedWords(in text: String) -> [String?] {
        let tokens = words(in: text)
        return tokens.indices.filter { isNegation(tokens[$0]) }.map { index in
            tokens[(index + 1)...].first {
                !isNegation($0) && !WriteRule.functionWords.contains($0)
            }
        }
    }

    static func words(in text: String) -> [String] {
        let straight = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return TextToken.tokenize(straight[...]).filter(\.isWord).map { String($0.text) }
    }
}

// ADR 0008 D136
/// The checks a write must pass before it replaces the shaped text, first failing one wins.
public enum WriteRule: String, Sendable, CaseIterable {
    /// The write is blank while the input is not.
    case empty
    /// The write is longer than the length cap.
    case length
    /// A run of digits was added, dropped or changed.
    case numbers
    /// In a cleanup, the numbers are in another order.
    case numberOrder
    /// The number of negations changed.
    case negations
    /// In a cleanup, a negation moved to another word.
    case negationPlace
    /// The write opens like a chat reply ("Sure, ...") and the input did not.
    case chatOpener
    /// In a cleanup, under half the write's content words are in the input.
    case sharedWords
    /// In a cleanup, under half the input's content words are in the write.
    case keptWords

    static func broken(
        by output: String, input: String, mode: TakeMode, limits: WriterLimits
    ) -> WriteRule? {
        allCases.first {
            $0.applies(in: mode) && $0.isBroken(by: output, input: input, limits: limits)
        }
    }

    func applies(in mode: TakeMode) -> Bool {
        switch self {
        case .numberOrder, .negationPlace, .sharedWords, .keptWords: mode == .dictate
        case .empty, .length, .numbers, .negations, .chatOpener: true
        }
    }

    private func isBroken(by output: String, input: String, limits: WriterLimits) -> Bool {
        switch self {
        case .empty:
            Self.isBlank(output) && !Self.isBlank(input)
        case .length:
            Double(output.count) > Double(input.count) * limits.lengthRatio
                + Double(limits.lengthSlack)
        case .numbers:
            ProtectedTokens.numbers(in: output).sorted()
                != ProtectedTokens.numbers(in: input).sorted()
        case .numberOrder:
            ProtectedTokens.numbers(in: output) != ProtectedTokens.numbers(in: input)
        case .negations:
            ProtectedTokens.negationCount(in: output) != ProtectedTokens.negationCount(in: input)
        case .negationPlace:
            ProtectedTokens.negatedWords(in: output) != ProtectedTokens.negatedWords(in: input)
        case .chatOpener:
            Self.opener(of: output).map { !Self.opens(input, with: $0) } ?? false
        case .sharedWords:
            Self.share(of: output, foundIn: input) < limits.minSharedWords
        case .keptWords:
            Self.share(of: input, foundIn: output) < limits.minSharedWords
        }
    }

    static let openers: [[String]] = [
        ["here", "is"], ["here's"], ["here", "are"], ["of", "course"], ["yes"], ["yeah"], ["no"],
        ["sure"], ["okay"], ["ok"], ["certainly"], ["absolutely"], ["alright"],
    ]

    static let functionWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "so", "if", "then", "of", "to", "in", "on", "at",
        "for", "with", "by", "from", "as", "is", "are", "was", "were", "be", "been", "am", "it",
        "its", "it's", "this", "that", "these", "those", "i", "me", "my", "we", "us", "our", "you",
        "your", "he", "him", "his", "she", "her", "they", "them", "their", "do", "does", "did",
        "have", "has", "had", "will", "would", "can", "could", "should", "just", "um", "uh",
        "like",
    ]

    private static let fillers: Set<String> = ["um", "uh", "so", "well", "like", "okay"]

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func opener(of text: String) -> [String]? {
        let words = ProtectedTokens.words(in: text)
        return openers.first { words.starts(with: $0) }
    }

    private static func opens(_ input: String, with opener: [String]) -> Bool {
        let words = ProtectedTokens.words(in: input)
        let leadingFillers = words.prefix(while: fillers.contains).count
        return (0...leadingFillers).contains { words.dropFirst($0).starts(with: opener) }
    }

    private static func share(of text: String, foundIn other: String) -> Double {
        let content = contentWords(in: text)
        let otherWords = Set(ProtectedTokens.words(in: other))
        guard !content.isEmpty else { return contentWords(in: other).isEmpty ? 1 : 0 }
        return Double(content.intersection(otherWords).count) / Double(content.count)
    }

    private static func contentWords(in text: String) -> Set<String> {
        Set(ProtectedTokens.words(in: text)).subtracting(functionWords)
    }
}
