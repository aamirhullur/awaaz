import Foundation
import Synchronization
import Testing

@testable import AwaazCuts

enum Fixture {
    struct Sentence: Decodable, Sendable {
        let text: String
        let words: [String]
        let inputIDs: [Int32]
        let wordOfToken: [Int?]
        let pCut: [Float]
        let cuts: [Int]

        enum CodingKeys: String, CodingKey {
            case text
            case words
            case inputIDs = "input_ids"
            case wordOfToken = "word_of_token"
            case pCut = "p_cut"
            case cuts = "cut_words_at_0_9"
        }
    }

    static func url(_ name: String) throws -> URL {
        try #require(
            Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    private static let loadedTokenizer = Result {
        try CutTokenizer(json: Data(contentsOf: url("tokenizer.json")))
    }

    static func tokenizer() throws -> CutTokenizer {
        try loadedTokenizer.get()
    }

    static func sentences() throws -> [Sentence] {
        try sentences(at: url("tagger-reference.json"))
    }

    static func sentences(at file: URL) throws -> [Sentence] {
        try JSONDecoder().decode([Sentence].self, from: Data(contentsOf: file))
    }

    static func tagger(
        maxTokens: Int = 512, threshold: Float = 0.9,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
        score: @escaping @Sendable ([Int32]) throws -> [Float]
    ) throws -> WordTagger {
        WordTagger(
            tokenizer: try tokenizer(),
            runtime: CutRuntime(threshold: threshold, maxTokens: maxTokens),
            scorer: FakeScorer(score: score), now: now)
    }
}

struct FakeScorer: CutScoring {
    let score: @Sendable ([Int32]) throws -> [Float]

    func pCut(_ ids: [Int32]) throws -> [Float] {
        try score(ids)
    }
}

struct FakeFailure: Error {}

final class FakeNow: Sendable {
    private let instant: Mutex<ContinuousClock.Instant>

    init(_ start: ContinuousClock.Instant) {
        instant = Mutex(start)
    }

    var now: ContinuousClock.Instant {
        instant.withLock { $0 }
    }

    func advance(by duration: Duration) {
        instant.withLock { $0 += duration }
    }
}

final class SeenLines: Sendable {
    private let lines = Mutex<[[Int32]]>([])

    func record(_ ids: [Int32]) {
        lines.withLock { $0.append(ids) }
    }

    var all: [[Int32]] {
        lines.withLock { $0 }
    }
}
