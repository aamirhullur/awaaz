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

    static func isNegation(_ word: String) -> Bool {
        negations.contains(word) || word.hasSuffix("n't")
    }

    static func negatedWords(in tokens: [String]) -> [NegatedPlace] {
        let isContent = { (word: String) in
            !isNegation(word) && !WriteRule.functionWords.contains(word)
        }
        return tokens.indices.filter { isNegation(tokens[$0]) }.map { index in
            NegatedPlace(
                before: tokens[..<index].last(where: isContent),
                after: tokens[(index + 1)...].first(where: isContent))
        }
    }

    static func words(in text: String) -> [String] {
        let straight = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return TextToken.tokenize(straight[...]).filter(\.isWord).map { String($0.text) }
    }
}

struct NegatedPlace: Equatable {
    var before: String?
    var after: String?
}

// ADR 0008 D136
struct Spoken {
    static let fillers: [[String]] = [
        ["um"], ["uh"], ["er"], ["erm"], ["hmm"], ["like"], ["so"], ["well"], ["okay"], ["ok"],
        ["alright"], ["all", "right"], ["basically"], ["actually"], ["sorry"], ["you", "know"],
        ["i", "mean"],
    ]

    static let cues: [[String]] = [
        ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"],
        ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"],
        (1...20).map(String.init),
    ]

    let text: String
    let numbers: [String]
    let numbersWithMarkers: [String]
    let allWords: [String]
    let words: [String]
    let contentWords: Set<String>
    let negations: Int
    let negatedWords: [NegatedPlace]

    init(_ text: String) {
        let body = text.replacing(/^[ \t]*\d+[.)][ \t]/.anchorsMatchLineEndings(), with: "")
        self.text = text
        numbers = body.matches(of: /\d+/).map { String($0.output) }
        numbersWithMarkers = text.matches(of: /\d+/).map { String($0.output) }
        allWords = ProtectedTokens.words(in: body)
        words = Self.withoutCues(Self.withoutFillers(allWords))
        contentWords = Set(words).subtracting(WriteRule.functionWords)
        negations = allWords.count(where: ProtectedTokens.isNegation)
        negatedWords = ProtectedTokens.negatedWords(in: words)
    }

    static func fillerLength(at index: Int, in words: [String]) -> Int? {
        fillers.first { words[index...].starts(with: $0) }?.count
    }

    private static func withoutFillers(_ words: [String]) -> [String] {
        var kept: [String] = []
        var index = 0
        while index < words.count {
            if let length = fillerLength(at: index, in: words) {
                index += length
            } else {
                kept.append(words[index])
                index += 1
            }
        }
        return kept
    }

    private static func withoutCues(_ words: [String]) -> [String] {
        let cueIndices =
            cues.map { counting in
                words.indices.reduce(into: [Int]()) { found, index in
                    if found.count < counting.count, words[index] == counting[found.count] {
                        found.append(index)
                    }
                }
            }.max { $0.count < $1.count } ?? []
        guard cueIndices.count >= 2 else { return words }
        var dropped = Set(cueIndices)
        for index in cueIndices where index > 0 && words[index - 1] == "number" {
            dropped.insert(index - 1)
        }
        return words.indices.filter { !dropped.contains($0) }.map { words[$0] }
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
        let output = Spoken(output)
        let input = Spoken(input)
        return allCases.first {
            $0.applies(in: mode) && $0.isBroken(by: output, input: input, limits: limits)
        }
    }

    func applies(in mode: TakeMode) -> Bool {
        switch self {
        case .numberOrder, .negationPlace, .sharedWords, .keptWords: mode == .dictate
        case .empty, .length, .numbers, .negations, .chatOpener: true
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
        case .numberOrder:
            ![output.numbers, output.numbersWithMarkers].contains(input.numbers)
        case .negations:
            output.negations != input.negations
        case .negationPlace:
            output.negatedWords != input.negatedWords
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
        ["sure"], ["okay"], ["ok"], ["certainly"], ["absolutely"], ["alright"], ["all", "right"],
    ]

    static let functionWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "so", "if", "then", "of", "to", "in", "on", "at",
        "for", "with", "by", "from", "as", "is", "are", "was", "were", "be", "been", "am", "it",
        "its", "it's", "this", "that", "these", "those", "i", "me", "my", "we", "us", "our", "you",
        "your", "he", "him", "his", "she", "her", "they", "them", "their", "do", "does", "did",
        "have", "has", "had", "will", "would", "can", "could", "should", "just",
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
            guard let length = Spoken.fillerLength(at: start, in: words) else { return false }
            start += length
        }
    }

    private static func share(of text: Spoken, foundIn other: Spoken) -> Double {
        let content = text.contentWords
        guard !content.isEmpty else { return other.contentWords.isEmpty ? 1 : 0 }
        return Double(content.intersection(other.allWords).count) / Double(content.count)
    }
}
