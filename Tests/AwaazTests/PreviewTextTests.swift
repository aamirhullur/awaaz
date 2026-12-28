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

    // ADR 0011 D444
    @Test("words shown over many updates are the ones the last text holds", arguments: 0..<6)
    func manyUpdatesReadAsTheLast(seed: Int) {
        let said = ["can", "you", "send", "it", "caf\u{E9}", "now,", "  then", "\nagain", "ok. "]
        var text = PreviewText()
        var parts: [String] = []
        var earlier: [PreviewText.Word] = []
        for step in 0..<60 {
            let turn = step * 7 + seed * 5
            parts.append(said[turn % said.count] + (turn % 11 == 0 ? "  " : " "))
            if turn % 9 == 4 { parts[parts.count / 2] = said[(turn / 9) % said.count] + " " }
            if turn % 13 == 6 { parts.removeLast(min(parts.count, 4)) }
            let firmParts = seed % 2 == 0 ? parts.count : max(0, parts.count - turn % 5)
            let committed = (seed == 3 ? " " : "") + parts.prefix(firmParts).joined()
            let volatile = parts.dropFirst(firmParts).joined()
            let at = now.addingTimeInterval(Double(step))
            text.show(committed: committed, volatile: volatile, at: at, firm: firm, arrive: arrive)
            let expected = PreviewText.tokenize(committed + " " + volatile)
            #expect(text.words.map(\.bare) == expected.map { $0.drop(while: \.isWhitespace) })
            let firmCount = PreviewText.tokenize(committed).count
            #expect(text.words.map(\.isVolatile) == expected.indices.map { $0 >= firmCount })
            for (old, new) in zip(earlier, text.words) {
                #expect(old.arriveStart == new.arriveStart)
                if old.bare != new.bare { #expect(new.firmStart == nil) }
            }
            earlier = text.words
        }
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
        #expect(text.visible(at: now).count == 5)
        #expect(text.visible(at: gone).count == 4)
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
}
