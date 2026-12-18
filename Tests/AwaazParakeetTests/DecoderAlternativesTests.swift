import AwaazCore
import Foundation
import Testing

@testable import AwaazParakeet

// ADR 0002 D193
@Suite struct DecoderAlternativesTests {
    static let blank = 1024

    @Test func runnersUpScoreFromTheEmittedTokensProbabilitySkippingBlank() throws {
        let kept = UnifiedRnntDecoder.alternatives(
            ids: [41, Self.blank, 87, 12, 300, 5], logits: [4, 3.5, 3, 2, 1.5, 1], emitted: 41,
            prob: 0.5, blank: Self.blank)
        #expect(kept.map { $0.token } == [87, 12, 300, 5])
        #expect(abs(kept[0].prob - Float(0.5 * exp(-1.0))) < 1e-6)
        #expect(abs(kept[1].prob - Float(0.5 * exp(-2.0))) < 1e-6)
    }

    @Test func runnersUpBelowAHundredthAreLeftOut() {
        let kept = UnifiedRnntDecoder.alternatives(
            ids: [41, 87, 12], logits: [9, 4, 1], emitted: 41, prob: 0.98, blank: Self.blank)
        #expect(kept.isEmpty)
    }

    @Test func noRunnersUpWhenTheEmittedTokenIsNotRanked() {
        let kept = UnifiedRnntDecoder.alternatives(
            ids: [87, 12], logits: [4, 3], emitted: 41, prob: 0.5, blank: Self.blank)
        #expect(kept.isEmpty)
    }

    @Test func timingsCarryRunnersUpAsTheirPiecesText() {
        let emission: ChunkProcessor.TokenWindow = (
            token: 7, timestamp: 10, confidence: 0.4, duration: 0,
            alternatives: [(token: 8, prob: 0.3), (token: 99, prob: 0.2)]
        )
        let timings = WholeUnifiedEngine.tokenTimings(
            from: [emission], secondsPerFrame: 0.08,
            vocabulary: [7: "\u{2581}sink", 8: "\u{2581}sync"])
        #expect(timings.first?.alternatives == [HeardWord.Alternative(text: " sync", score: 0.3)])
    }

    @Test func specialEntriesAndPunctuationAreNeverRunnersUp() {
        let kept = Tokenizer.alternatives(
            [
                (token: 0, prob: 0.3), (token: 1, prob: 0.2), (token: 2, prob: 0.1),
                (token: 3, prob: 0.08), (token: 4, prob: 0.05), (token: 5, prob: 0.04),
            ],
            in: [0: "<unk>", 1: ",", 2: "\u{2581}.", 3: "\u{2581}", 4: "<|en|>", 5: "um"])
        #expect(kept == [HeardWord.Alternative(text: "um", score: 0.04)])
    }

    @Test func atMostThreeSpelledRunnersUpAreKeptAfterTheOthersAreLeftOut() {
        let kept = Tokenizer.alternatives(
            [
                (token: 0, prob: 0.3), (token: 1, prob: 0.2), (token: 2, prob: 0.1),
                (token: 3, prob: 0.08), (token: 4, prob: 0.05), (token: 5, prob: 0.04),
            ],
            in: [0: "<unk>", 1: "\u{2581}plum", 2: ",", 3: "um", 4: "\u{2581}plim", 5: "am"])
        #expect(kept.map(\.text) == [" plum", "um", " plim"])
    }
}
