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
    /// The share of a cleanup's content words that must appear in the input.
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
    /// Words that turn a statement around. Any word ending in n't counts too.
    static let negations: Set<String> = [
        "not", "no", "never", "none", "nobody", "nothing", "nowhere", "neither", "nor", "without",
        "cannot",
    ]

    /// Every run of digits in `text`, in order.
    static func numbers(in text: String) -> [String] {
        text.matches(of: /\d+/).map { String($0.output) }
    }

    /// How many negations `text` holds.
    static func negationCount(in text: String) -> Int {
        words(in: text).count { negations.contains($0) || $0.hasSuffix("n't") }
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
    /// The number of negations changed.
    case negations
    /// The write opens like a chat reply ("Sure, ...") and the input did not.
    case chatOpener
    /// In a cleanup, under half the write's content words are in the input.
    case sharedWords

    /// The first rule `output` breaks as a write for `input` in `mode`, or nil when it passes.
    static func broken(
        by output: String, input: String, mode: TakeMode, limits: WriterLimits
    ) -> WriteRule? {
        allCases.first {
            $0.applies(in: mode) && $0.isBroken(by: output, input: input, limits: limits)
        }
    }

    /// Whether the rule checks writes in `mode`: a rewrite may change most words.
    func applies(in mode: TakeMode) -> Bool {
        switch self {
        case .sharedWords: mode == .dictate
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
        case .negations:
            ProtectedTokens.negationCount(in: output) != ProtectedTokens.negationCount(in: input)
        case .chatOpener:
            Self.opener(of: output).map { $0 != Self.opener(of: input) } ?? false
        case .sharedWords:
            Self.sharedShare(of: output, in: input) < limits.minSharedWords
        }
    }

    static let openers: [[String]] = [
        ["here", "is"], ["here's"], ["here", "are"], ["of", "course"], ["yes"], ["yeah"], ["no"],
        ["sure"], ["okay"], ["ok"], ["certainly"], ["absolutely"], ["alright"],
    ]

    /// Function words left out when comparing content words.
    static let functionWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "so", "if", "then", "of", "to", "in", "on", "at",
        "for", "with", "by", "from", "as", "is", "are", "was", "were", "be", "been", "am", "it",
        "its", "it's", "this", "that", "these", "those", "i", "me", "my", "we", "us", "our", "you",
        "your", "he", "him", "his", "she", "her", "they", "them", "their", "do", "does", "did",
        "have", "has", "had", "will", "would", "can", "could", "should", "just", "um", "uh",
        "like",
    ]

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func opener(of text: String) -> [String]? {
        let words = ProtectedTokens.words(in: text)
        return openers.first { words.starts(with: $0) }
    }

    private static func sharedShare(of output: String, in input: String) -> Double {
        let written = Set(ProtectedTokens.words(in: output)).subtracting(functionWords)
        guard !written.isEmpty else { return 1 }
        let heard = Set(ProtectedTokens.words(in: input))
        return Double(written.intersection(heard).count) / Double(written.count)
    }
}
