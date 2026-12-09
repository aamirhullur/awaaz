import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D391
@Suite nonisolated struct DispatchFrameTests {
    @Test func itStartsWhereTheCardStands() {
        #expect(DispatchFrame.at(0) == .still)
    }

    @Test func theCardWaitsWhileTheWordsLeave() {
        let frame = DispatchFrame.at(Brand.Timing.dispatchLead.seconds)
        #expect(frame.progress == 0)
        #expect(frame.opacity == 1)
        #expect(frame.contentOpacity < 0.05)
    }

    @Test func theWordsAreGoneBeforeTheCardLooksSmaller() throws {
        let visiblySmaller = 0.05 / (1 - Brand.Panel.dispatchScale)
        let shrunk = try #require(
            (0...1000).map { Double($0) / 1000 }
                .first { DispatchFrame.at($0).progress >= visiblySmaller })
        let frame = DispatchFrame.at(shrunk)
        let words = frame.contentOpacity * frame.opacity
        #expect(
            words <= 0.05,
            "at \(Int(shrunk * 1000)) ms the card is 5% smaller and the words are at \(words)")
    }

    @Test func itEndsWithNothingShown() {
        let end = DispatchFrame.at(DispatchFrame.duration.seconds)
        #expect(end.opacity == 0)
        #expect(end.contentOpacity < 0.01)
        #expect(end.progress > 0.95)
    }

    // ADR 0011 D392
    @Test func theInsertedCheckReadsSolidBeforeTheWordsLeave() {
        let hold = Brand.Timing.dispatchHold.seconds
        let solid = (0...1000).map { Double($0) / 1000 }.filter { elapsed in
            let arrived = Brand.Motion.rowSwap.incomingOpacity(elapsed: elapsed)
            let leaving = elapsed < hold ? 1 : DispatchFrame.at(elapsed - hold).contentOpacity
            return arrived * leaving >= 0.9
        }
        #expect(solid.count >= 150, "the check reads solid for \(solid.count) ms")
    }
}
