import Foundation
import Testing

@testable import Awaaz

@Suite struct PreviewTextTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let firm = Brand.Motion.textFirm
    let arrive = Brand.Motion.textArrive
    let out = Brand.Motion.textSettleOut
    let arrival = Brand.Motion.textSettleIn

    @Test func tokensCarryTheWhitespaceBeforeThem() {
        #expect(PreviewText.tokenize("  can you  send") == ["can", " you", "  send"])
        #expect(PreviewText.tokenize("") == [])
    }

    @Test func committingAWordFirmsItAndNothingElse() {
        var text = PreviewText()
        text.show(committed: "can", volatile: "you send", at: now, firm: firm, arrive: arrive)
        #expect(text.words.map(\.isVolatile) == [false, true, true])
        #expect(text.words.allSatisfy { $0.firmStart == nil })
        let later = now.addingTimeInterval(1)
        text.show(committed: "can you send", volatile: "the", at: later, firm: firm, arrive: arrive)
        #expect(text.words.map(\.isVolatile) == [false, false, false, true])
        #expect(text.words[0].firmStart == nil)
        #expect(text.words[1].firmStart == later)
        #expect(text.words[2].firmStart == later.addingTimeInterval(firm.stagger))
    }

    @Test func newWordsFadeInFromTheLeftAndWordsThatStayDoNot() {
        var text = PreviewText()
        text.show(committed: "can you", volatile: "", at: now, firm: firm, arrive: arrive)
        #expect(text.words.map(\.arriveStart) == [now, now.addingTimeInterval(arrive.stagger)])
        let later = now.addingTimeInterval(1)
        text.show(committed: "can you send it", volatile: "", at: later, firm: firm, arrive: arrive)
        #expect(
            text.words.map(\.arriveStart) == [
                now, now.addingTimeInterval(arrive.stagger), later,
                later.addingTimeInterval(arrive.stagger),
            ])
    }

    @Test func aWordThatChangesInPlaceKeepsItsFade() {
        var text = PreviewText()
        text.show(committed: "can", volatile: "yo", at: now, firm: firm, arrive: arrive)
        let later = now.addingTimeInterval(0.05)
        text.show(committed: "can", volatile: "you", at: later, firm: firm, arrive: arrive)
        #expect(text.words[1].text == " you")
        #expect(text.words[1].arriveStart == now.addingTimeInterval(arrive.stagger))
    }

    @Test func releaseFirmsTheVolatileTailFromTheLeft() {
        var text = PreviewText()
        text.show(committed: "can", volatile: "you send", at: now, firm: firm, arrive: arrive)
        text.firmAll(at: now, firm: firm)
        #expect(text.words.allSatisfy { !$0.isVolatile })
        #expect(text.words.map(\.firmStart) == [nil, now, now.addingTimeInterval(firm.stagger)])
    }

    @Test func aWriterThatRepeatsTheTranscriptMovesNothing() {
        var text = PreviewText()
        text.show(committed: "Hello there.", volatile: "", at: now, firm: firm, arrive: arrive)
        text.write("Hel", isFinal: false, at: now, out: out, in: arrival)
        text.write("Hello there.", isFinal: true, at: now, out: out, in: arrival)
        #expect(text.leaving.isEmpty)
        #expect(text.words.map(\.text) == ["Hello", " there."])
        #expect(text.words.allSatisfy { $0.appearStart == nil })
    }

    @Test func theSettleStartsAtTheFirstDifferentWord() {
        var text = PreviewText()
        text.show(
            committed: "um can you send it", volatile: "", at: now, firm: firm, arrive: arrive)
        text.write("Can you send it?", isFinal: true, at: now, out: out, in: arrival)
        #expect(text.leaving.count == 5)
        #expect(text.leaving[0].leaveStart == now)
        #expect(text.leaving[4].leaveStart == now.addingTimeInterval(4 * out.stagger))
        let gone = now.addingTimeInterval(4 * out.stagger + out.duration)
        #expect(text.leavingEnds == gone)
        #expect(text.words.map(\.text) == ["Can", " you", " send", " it?"])
        #expect(text.words[0].appearStart == gone)
        #expect(text.words[1].appearStart == gone.addingTimeInterval(arrival.stagger))
        #expect(text.isLeaving(at: now))
        #expect(!text.isLeaving(at: gone))
    }

    @Test func wordsBeforeTheFirstChangeStayPut() {
        var text = PreviewText()
        text.show(committed: "send it to priya", volatile: "", at: now, firm: firm, arrive: arrive)
        text.write("send it to Priya", isFinal: true, at: now, out: out, in: arrival)
        #expect(text.leaving.map { $0.leaveStart != nil } == [false, false, false, true])
        #expect(text.words.map { $0.appearStart != nil } == [false, false, false, true])
    }

    @Test func aTranscriptLongerThanTheFinalTextLeavesItsTail() {
        #expect(
            PreviewText.divergence(
                of: ["Hello"],
                from: [
                    .init(text: "Hello", isVolatile: false),
                    .init(text: " um", isVolatile: false),
                ], isFinal: true) == 1)
        #expect(
            PreviewText.divergence(
                of: ["Hello"],
                from: [
                    .init(text: "Hello", isVolatile: false),
                    .init(text: " um", isVolatile: false),
                ], isFinal: false) == nil)
    }

    // ADR 0011 D443
    @Test func theTextSettlesWhenItsLastWordStopsChanging() {
        var text = PreviewText()
        #expect(text.settlesAt(firm: firm, arrive: arrive, in: arrival) == .distantPast)
        text.show(committed: "can", volatile: "you send", at: now, firm: firm, arrive: arrive)
        #expect(
            text.settlesAt(firm: firm, arrive: arrive, in: arrival)
                == now.addingTimeInterval(2 * arrive.stagger).addingTimeInterval(arrive.duration))
        let later = now.addingTimeInterval(1)
        text.firmAll(at: later, firm: firm)
        #expect(
            text.settlesAt(firm: firm, arrive: arrive, in: arrival)
                == later.addingTimeInterval(firm.stagger).addingTimeInterval(firm.duration))
        let written = later.addingTimeInterval(1)
        text.write("Can we go", isFinal: true, at: written, out: out, in: arrival)
        let settles = text.settlesAt(firm: firm, arrive: arrive, in: arrival)
        #expect(settles > text.leavingEnds)
        #expect(settles == text.words.last?.appearStart?.addingTimeInterval(arrival.duration))
    }
}
