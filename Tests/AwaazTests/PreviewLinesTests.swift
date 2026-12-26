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

    @Test(arguments: [0, 1, 12, 40, 120]) func aShortTextIsKeptWhole(count: Int) {
        var lines = PreviewLines()
        let words = words(count)
        let tail = lines.tail(of: words, width: width)
        #expect(tail.words == words)
        #expect(tail.dropped == 0)
    }

    // ADR 0011 D430
    @Test(arguments: [(14, 0), (15, 0), (16, 9), (17, 10)])
    func nothingIsCutUpToFifteenLines(count: Int, dropped: Int) {
        var lines = PreviewLines()
        let words = (0..<count).map {
            PreviewText.Word(text: $0 == 0 ? "one" : "\nmore", isVolatile: false)
        }
        #expect(lines.tail(of: words, width: width).dropped == dropped)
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
                let followed = following.tail(of: words, width: width)
                let found = fresh.tail(of: words, width: width)
                #expect(followed.words == found.words, "edit \(step)")
                #expect(followed.dropped == found.dropped, "edit \(step)")
            }
        }
    }

    // ADR 0011 D426
    @Test func theFirstLetterDecidesTheDirectionHoweverLateItComes() {
        var following = PreviewLines()
        let numbers = (0..<400).map {
            PreviewText.Word(text: ($0 == 0 ? "" : " ") + "\($0 * 37 % 1000)", isVolatile: false)
        }
        let hebrew = PreviewText.Word(text: " \u{5E9}\u{5DC}\u{5D5}\u{5DD}", isVolatile: false)
        let english = PreviewText.Word(text: " garden", isVolatile: false)
        for words in [
            numbers, numbers + [hebrew], numbers + [english], numbers + [english, hebrew],
            numbers + [hebrew, english], numbers,
        ] {
            var fresh = PreviewLines()
            let followed = following.tail(of: words, width: width)
            let found = fresh.tail(of: words, width: width)
            #expect(found.dropped > 7)
            #expect(followed.words.map(\.text) == found.words.map(\.text))
        }
    }
}
