import AwaazCore
import AwaazWriting
import Foundation
import Testing

// ADR 0019 D18
@Suite struct LostWordsTests {
    private func lost(_ heard: String, cutting words: Set<Int> = []) -> [String] {
        Shaper.cleaned(heard, mode: .dictate, locale: Locales.english).cutting(words: words)
            .lostWords
    }

    @Test func wordsTakenBackAreLost() {
        #expect(
            lost("Let's meet on Monday, no wait, on Tuesday", cutting: [2, 3, 4, 5])
                == ["on Monday, no wait,"])
    }

    @Test(arguments: [
        "um we should go", "We should, uh, go", "I think I think we should go",
        "put it on the the shelf", "put it on the, um, the shelf",
    ])
    func aFillerOrAStutterLosesNothing(heard: String) {
        let cleaned = Shaper.cleaned(heard, mode: .dictate, locale: Locales.english)
        #expect(!cleaned.removed.isEmpty, "the cleanup took nothing out of this one")
        #expect(cleaned.lostWords.isEmpty)
    }

    @Test func aSoundTheCutTookOutLosesNothing() {
        #expect(lost("the lamp hmm is lit", cutting: [2]).isEmpty)
    }

    @Test func aWordSaidThreeTimesLosesNothing() {
        #expect(lost("put it in the the the box").isEmpty)
    }

    @Test func wordsThatOnlyLookLikeAStutterAreLost() {
        #expect(
            lost("So what next? What do you think", cutting: [1, 2]) == ["what next?"],
            "the next word comes again, the one after it does not")
        #expect(
            lost("they left and we left", cutting: [1]) == ["left"],
            "the word comes again, but not right after")
    }

    @Test func everyStretchIsNamedInTheOrderItWasSaid() {
        let heard = "Um send the red, no, the blue one to the the office on Monday, wait, on Friday"
        #expect(
            lost(heard, cutting: [1, 2, 3, 10, 11, 12])
                == ["the red, no,", "on Monday, wait,"])
    }

    @Test func aFillerInsideAStretchIsPartOfWhatWasSaid() {
        #expect(
            lost("Let's meet on Monday, uh, no wait, on Tuesday", cutting: [2, 3, 4, 5])
                == ["on Monday, uh, no wait,"])
    }

    @Test func aFillerAtAStretchesEdgeIsLeftOut() {
        #expect(
            lost("We should, um, we need to finish", cutting: [0, 1]) == ["We should,"])
    }

    @Test func aMovedFullStopIsNotALostWord() {
        #expect(lost("We are leaving uh. Lock the door").isEmpty)
        #expect(
            lost("We are leaving now, no, later.", cutting: [3, 4]) == ["now, no,"])
    }

    @Test func aTakeNobodyCutLosesNothing() {
        #expect(lost("Let's meet on Tuesday").isEmpty)
        #expect(ShapedText(heard: "").lostWords.isEmpty)
    }
}
