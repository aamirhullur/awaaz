import AwaazWriting
import Foundation
import Testing

@testable import AwaazCuts

// ADR 0019 D3
@Suite struct CutTokenizerTests {
    @Test func everyReferenceSentenceGetsHuggingFacesIDs() throws {
        let tokenizer = try Fixture.tokenizer()
        let sentences = try Fixture.sentences()
        #expect(sentences.count == 14)
        for sentence in sentences {
            #expect(sentence.words.joined(separator: " ") == sentence.text)
            #expect(tokenizer.line(sentence.words).ids == sentence.inputIDs, "\(sentence.text)")
        }
    }

    @Test func eachWordEncodedAloneMatchesTheWholeLine() throws {
        let tokenizer = try Fixture.tokenizer()
        for sentence in try Fixture.sentences() {
            let joined = tokenizer.encode(sentence.text, spaced: false)
            let line = tokenizer.line(sentence.words)
            #expect([tokenizer.cls] + joined + [tokenizer.sep] == line.ids, "\(sentence.text)")
        }
    }

    @Test func accentedLettersAreComposedFirst() throws {
        let tokenizer = try Fixture.tokenizer()
        let composed = tokenizer.encode("caf\u{E9}", spaced: true)
        let decomposed = tokenizer.encode("cafe\u{301}", spaced: true)
        #expect(composed == decomposed)
    }

    @Test func aFileThatIsNotByteLevelBPEIsRefused() throws {
        let json = #"{"model": {"type": "WordPiece", "vocab": {}, "merges": []}}"#
        #expect(throws: CutTokenizer.TokenizerError.unsupported("model")) {
            try CutTokenizer(json: Data(json.utf8))
        }
    }
}

// ADR 0019 D4
@Suite struct FirstTokenTests {
    @Test func eachWordsFirstTokenMatchesTheReference() throws {
        let tokenizer = try Fixture.tokenizer()
        for sentence in try Fixture.sentences() {
            let expected = sentence.words.indices.map { word in
                sentence.wordOfToken.firstIndex(of: word)
            }
            #expect(tokenizer.line(sentence.words).firstTokens == expected, "\(sentence.text)")
        }
    }

    @Test func eachWordIsDecidedByItsOwnFirstTokenTheLastIncluded() throws {
        let line = try Fixture.tokenizer().line(["A", "B", "C"])
        #expect(line.firstTokens == [1, 2, 3])
    }

    @Test func aTokenThatHoldsOnlyTheSpaceNeverDecidesAWord() throws {
        let tokenizer = try Fixture.tokenizer()
        let line = tokenizer.line(["Meet", "at", "\u{6771}\u{4EAC}", "station"])
        let tokyo = tokenizer.encode("\u{6771}\u{4EAC}", spaced: true)
        #expect(tokyo.first == tokenizer.encode(" ", spaced: false).first)
        #expect(line.firstTokens == [1, 2, 4, 3 + tokyo.count])
    }

    @Test func theReferenceScoresGiveTheReferenceCuts() throws {
        let sentences = try Fixture.sentences()
        let tagger = try Fixture.tagger { ids in
            try #require(sentences.first { $0.inputIDs == ids }).pCut
        }
        for sentence in sentences {
            let cuts = try tagger.cuts(in: CutWords(sentence.text), by: .now + .seconds(60))
            #expect(cuts == Set(sentence.cuts), "\(sentence.text)")
        }
    }
}
