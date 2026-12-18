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

    /// Claude Desktop's Quick Write cleanup guards.
    public static let standard = WriterLimits(
        maxInputBytes: 5120, baseBudget: .milliseconds(4000), budgetPerByte: .milliseconds(4),
        maxBudget: .milliseconds(9000), lengthRatio: 1.25, lengthSlack: 10)

    /// Creates limits.
    public init(
        maxInputBytes: Int, baseBudget: Duration, budgetPerByte: Duration, maxBudget: Duration,
        lengthRatio: Double, lengthSlack: Int
    ) {
        self.maxInputBytes = maxInputBytes
        self.baseBudget = baseBudget
        self.budgetPerByte = budgetPerByte
        self.maxBudget = maxBudget
        self.lengthRatio = lengthRatio
        self.lengthSlack = lengthSlack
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

    static func isNegation(_ word: String) -> Bool {
        negations.contains(word) || word.hasSuffix("n't")
    }

    static func words(in text: String) -> [String] {
        let straight = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return TextToken.tokenize(straight[...]).filter(\.isWord).map { String($0.text) }
    }
}

// ADR 0008 D136
struct Spoken {
    static let leadIns: [[String]] = [
        ["um"], ["uh"], ["er"], ["erm"], ["hmm"], ["like"], ["so"], ["well"], ["okay"], ["ok"],
        ["alright"], ["all", "right"], ["basically"], ["actually"], ["sorry"], ["you", "know"],
        ["i", "mean"],
    ]

    let text: String
    let numbers: [String]
    let numbersWithMarkers: [String]
    let allWords: [String]
    let negations: Int

    init(_ text: String) {
        let body = text.replacing(/^[ \t]*\d+[.)][ \t]/.anchorsMatchLineEndings(), with: "")
        self.text = text
        numbers = body.matches(of: /\d+/).map { String($0.output) }
        numbersWithMarkers = text.matches(of: /\d+/).map { String($0.output) }
        allWords = ProtectedTokens.words(in: body)
        negations = allWords.count(where: ProtectedTokens.isNegation)
    }

    static func leadInLength(at index: Int, in words: [String]) -> Int? {
        leadIns.first { words[index...].starts(with: $0) }?.count
    }
}

// ADR 0008 D136
/// The checks a write must pass before it replaces the shaped text, first failing one wins.
public enum WriteRule: String, Sendable, CaseIterable {
    /// The write is blank while the input is not.
    case empty
    /// The write is longer than the length cap.
    case length
    /// In a rewrite, a run of digits was added, dropped or changed.
    case numbers
    /// In a rewrite, the number of negations changed.
    case negations
    /// In a rewrite, the write opens like a chat reply ("Sure, ...") and the input did not.
    case chatOpener
    /// In a cleanup, a kept word was not said in that order, or a dropped word may not be dropped.
    case saidWords

    static func broken(
        by output: String, input: String, mode: TakeMode, limits: WriterLimits
    ) -> WriteRule? {
        let output = Spoken(output)
        let input = Spoken(input)
        return allCases.first {
            $0.applies(in: mode) && $0.isBroken(by: output, input: input, limits: limits)
        }
    }

    func applies(in mode: TakeMode) -> Bool {
        switch self {
        case .empty, .length: true
        case .numbers, .negations, .chatOpener: mode != .dictate
        case .saidWords: mode == .dictate
        }
    }

    private func isBroken(by output: Spoken, input: Spoken, limits: WriterLimits) -> Bool {
        switch self {
        case .empty:
            Self.isBlank(output.text) && !Self.isBlank(input.text)
        case .length:
            Double(output.text.count) > Double(input.text.count) * limits.lengthRatio
                + Double(limits.lengthSlack)
        case .numbers:
            ![output.numbers, output.numbersWithMarkers].map { $0.sorted() }
                .contains(input.numbers.sorted())
        case .negations:
            output.negations != input.negations
        case .chatOpener:
            Self.opener(of: output).map { !Self.opens(input, with: $0) } ?? false
        case .saidWords:
            !SaidWords.keeps(output.text, from: input.text)
        }
    }

    static let openers: [[String]] = [
        ["here", "is"], ["here's"], ["here", "are"], ["of", "course"], ["yes"], ["yeah"], ["no"],
        ["sure"], ["okay"], ["ok"], ["certainly"], ["absolutely"], ["alright"], ["all", "right"],
    ]

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func opener(of text: Spoken) -> [String]? {
        openers.first { text.allWords.starts(with: $0) }
    }

    private static func opens(_ input: Spoken, with opener: [String]) -> Bool {
        let words = input.allWords
        var start = 0
        while true {
            if words.dropFirst(start).starts(with: opener) { return true }
            guard let length = Spoken.leadInLength(at: start, in: words) else { return false }
            start += length
        }
    }
}
