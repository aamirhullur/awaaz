import AwaazWriting
import Foundation
import Testing

@testable import AwaazCuts

enum RealCutModel {
    static let folder = ProcessInfo.processInfo.environment["AWAAZ_CUTS_MODEL"].map {
        URL(filePath: $0, directoryHint: .isDirectory)
    }
}

// ADR 0019 D11
@Suite(
    .enabled(
        if: RealCutModel.folder != nil,
        "set AWAAZ_CUTS_MODEL to a cut model folder to run the real model"))
struct RealCutModelTests {
    @Test func theRealModelGivesTheReferenceScoresAndCuts() throws {
        let folder = try #require(RealCutModel.folder)
        let tagger = try WordTagger.load(from: folder)
        for sentence in try Fixture.sentences() {
            let ids = tagger.tokenizer.line(sentence.words).ids
            #expect(ids == sentence.inputIDs, "\(sentence.text)")
            let scores = try tagger.scorer.pCut(ids)
            #expect(scores.count == sentence.pCut.count, "\(sentence.text)")
            for (score, expected) in zip(scores, sentence.pCut) {
                #expect(abs(score - expected) <= 1e-2, "\(sentence.text)")
            }
            let cuts = try tagger.cuts(in: CutWords(sentence.text), by: .now + .seconds(60))
            #expect(cuts == Set(sentence.cuts), "\(sentence.text)")
        }
    }
}
