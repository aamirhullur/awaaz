import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D425
@Suite struct PreviewLinesTests {
    let width = Brand.Panel.cardWidth - 2 * Brand.Panel.paddingHorizontal
    let said = [
        "please", "move", "the", "garden", "meeting", "to", "friday", "and", "tell", "marlow",
        "that", "our", "draft", "needs", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "careful", "review",
    ]

    func words(_ count: Int, from first: Int = 0) -> [PreviewText.Word] {
        let text = (0..<count).map { said[(($0 + first) * 7 + $0 / 9) % said.count] }
        return PreviewText.tokenize(text.joined(separator: " ")).map {
            PreviewText.Word(text: $0, isVolatile: false)
        }
    }

    @Test(arguments: [0, 1, 12, 40]) func aShortTextIsKeptWhole(count: Int) {
        var lines = PreviewLines()
        let words = words(count)
        let tail = lines.tail(of: words, width: width)
        #expect(tail.words == words)
        #expect(tail.dropped == 0)
    }

    @Test func theWordsComposedDoNotGrowWithTheTake() {
        var counts: [Int] = []
        for count in [600, 9000] {
            var lines = PreviewLines()
            let words = words(count)
            let tail = lines.tail(of: words, width: width)
            counts.append(tail.words.count)
            let kept = tail.words.map(\.text).joined().filter { $0 != "\u{200E}" }
            #expect(tail.dropped > 0)
            #expect(words.map(\.text).joined().hasSuffix(kept))
        }
        #expect(counts.allSatisfy { (30...200).contains($0) }, "\(counts)")
    }

    @Test func aWordWithNoEndIsCutToo() {
        var lines = PreviewLines()
        let endless = PreviewText.Word(
            text: String(repeating: "abcde", count: 4000), isVolatile: false)
        let tail = lines.tail(of: [endless], width: width)
        #expect(tail.words.count == 1)
        #expect(tail.words[0].text.count < 1000)
        #expect(endless.text.hasSuffix(tail.words[0].text))
    }

    @Test func followingATakeFindsTheLinesAFreshLookFinds() {
        var following = PreviewLines()
        var edits: [[PreviewText.Word]] = (1...40).map { words($0 * 9) }
        let long = words(400)
        edits.append(words(400, from: 3))
        for index in [0, 1, 200, 397, 398, 399] {
            var changed = long
            changed[index].text = " somewhat different"
            edits.append(changed)
            edits.append(long)
        }
        edits += [Array(long.prefix(150)), [], long, words(30), long]
        for (step, words) in edits.enumerated() {
            for width in [width, step.isMultiple(of: 7) ? 300 : width] {
                var fresh = PreviewLines()
                #expect(
                    following.tail(of: words, width: width) == fresh.tail(of: words, width: width),
                    "edit \(step)")
            }
        }
    }

    @Test func aStillTextAsksForTheSameMoment() {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var word = PreviewText.Word(text: "can", isVolatile: false)
        word.arriveStart = start
        let tail = PreviewTail(words: [word], dropped: 0)
        let moving = start.addingTimeInterval(0.05)
        #expect(tail.moment(at: start) == start)
        #expect(tail.moment(at: moving) == moving)
        let still = [0.2, 1, 60].map { tail.moment(at: start.addingTimeInterval($0)) }
        #expect(Set(still).count == 1)
        #expect(
            Brand.Motion.textArrive.progress(elapsed: still[0].timeIntervalSince(start)) == 1)
        #expect(PreviewTail(words: [], dropped: 0).moment(at: start) == .distantFuture)
    }
}
