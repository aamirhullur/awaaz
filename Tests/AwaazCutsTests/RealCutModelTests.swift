import AwaazCore
import AwaazWriting
import Foundation
import Testing

@testable import AwaazCuts

enum RealCutModel {
    static let folder = ProcessInfo.processInfo.environment["AWAAZ_CUTS_MODEL"].map {
        URL(filePath: $0, directoryHint: .isDirectory)
    }

    static let reference = folder.map { $0.appending(path: "tagger-reference.json") }
        .flatMap {
            FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) ? $0 : nil
        }
}

// ADR 0019 D11
@Suite(
    .enabled(
        if: RealCutModel.folder != nil,
        "set AWAAZ_CUTS_MODEL to a cut model folder to run the real model"))
struct RealCutModelTests {
    @Test func theRealTokenizerGivesTheReferenceIDs() throws {
        let folder = try #require(RealCutModel.folder)
        let tagger = try WordTagger.load(from: folder)
        for sentence in try Fixture.sentences() {
            #expect(
                tagger.tokenizer.line(sentence.words).ids == sentence.inputIDs, "\(sentence.text)")
        }
    }

    @Test(
        .enabled(
            if: RealCutModel.reference != nil,
            "the model folder holds no tagger-reference.json of its own"))
    func theRealModelGivesItsOwnReferenceScoresAndCuts() throws {
        let folder = try #require(RealCutModel.folder)
        let reference = try #require(RealCutModel.reference)
        let tagger = try WordTagger.load(from: folder)
        for sentence in try Fixture.sentences(at: reference) {
            let scores = try tagger.scorer.pCut(tagger.tokenizer.line(sentence.words).ids)
            #expect(scores.count == sentence.pCut.count, "\(sentence.text)")
            for (score, expected) in zip(scores, sentence.pCut) {
                #expect(abs(score - expected) <= 1e-2, "\(sentence.text)")
            }
            let cuts = try tagger.cuts(in: CutWords(sentence.text), by: .now + .seconds(60))
            #expect(
                cuts == CutReason.reasoned(Set(sentence.cuts), in: sentence.words[...]),
                "\(sentence.text)")
        }
    }

    // ADR 0019 D16
    @Test(
        "the real model takes out what was corrected and keeps every list",
        arguments: [
            (
                "The shop is open on Friday, Saturday, Sunday.",
                "The shop is open on Friday, Saturday, Sunday."
            ),
            ("Can you ask Dana, Omar about it?", "Can you ask Dana, Omar about it?"),
            ("The trip covers June, July, August.", "The trip covers June, July, August."),
            ("What now? What are the options?", "What now? What are the options?"),
            (
                "Let's schedule a meeting at 3 p.m., actually make it 4 p.m.",
                "Let's schedule a meeting at 4 p.m."
            ),
            ("Let's meet on Thursday, no wait, on Friday.", "Let's meet on Friday."),
            ("We should, we need to finish the report.", "We need to finish the report."),
        ])
    func theRealModelCutsCorrectionsAndKeepsLists(heard: String, expected: String) async throws {
        let folder = try #require(RealCutModel.folder)
        let tagger = CutTagger(locate: { folder })
        let answer = await tagger.cut(ShapedText(heard: heard), by: .now + .seconds(60))
        #expect(answer.fallback == nil)
        #expect(answer.text.text == expected)
    }
}
