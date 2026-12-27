import AwaazCore
import Foundation
import Testing

@testable import Awaaz

@Suite struct WordChangesTests {
    private typealias Segment = WordChanges.Segment

    @Test func punctuationThatClosesAWordIsItsOwnToken() {
        #expect(
            WordChanges.tokens(in: "near the Dock? Look.")
                == [
                    .init(text: "near", spaced: true), .init(text: "the", spaced: true),
                    .init(text: "Dock", spaced: true), .init(text: "?", spaced: false),
                    .init(text: "Look", spaced: true), .init(text: ".", spaced: false),
                ])
    }

    @Test func aLonePunctuationMarkStaysAWord() {
        #expect(WordChanges.tokens(in: "a - b ?").map(\.text) == ["a", "-", "b", "?"])
    }

    @Test func theSameWordsAreOneKeptRun() {
        let changes = WordChanges(said: "check the pill", written: "check the pill")
        #expect(changes.segments == [Segment(kind: .kept, text: "check the pill", spaced: true)])
    }

    @Test func aCapitalTheWriterAddedIsNotAChange() {
        let changes = WordChanges(said: "can you", written: "Can you")
        #expect(changes.segments == [Segment(kind: .kept, text: "Can you", spaced: true)])
    }

    @Test func fillersAreRemovedAndPunctuationAdded() {
        let changes = WordChanges(said: "um so can you uh check", written: "Can you check?")
        #expect(
            changes.segments == [
                Segment(kind: .removed, text: "um so", spaced: true),
                Segment(kind: .kept, text: "Can you", spaced: true),
                Segment(kind: .removed, text: "uh", spaced: true),
                Segment(kind: .kept, text: "check", spaced: true),
                Segment(kind: .added, text: "?", spaced: false),
            ])
    }

    @Test func aSwapListsTheDroppedWordsBeforeTheWrittenOnes() {
        let changes = WordChanges(said: "look at it first", written: "start with it")
        #expect(
            changes.segments == [
                Segment(kind: .removed, text: "look at", spaced: true),
                Segment(kind: .added, text: "start with", spaced: true),
                Segment(kind: .kept, text: "it", spaced: true),
                Segment(kind: .removed, text: "first", spaced: true),
            ])
    }

    @Test func whatWasHeardKeepsTheRemovedRuns() {
        let changes = WordChanges(said: "um so can you uh check", written: "Can you check?")
        #expect(String(HistoryHeard.heard(changes).characters) == "um so Can you uh check")
    }

    @Test func emptyTextOnEitherSideIsAllOneChange() {
        #expect(
            WordChanges(said: "", written: "Hello.").segments
                == [Segment(kind: .added, text: "Hello.", spaced: true)])
        #expect(
            WordChanges(said: "um", written: "").segments
                == [Segment(kind: .removed, text: "um", spaced: true)])
        #expect(WordChanges(said: "", written: "").segments.isEmpty)
    }

    @Test func everyShortPairReadsAsTheWholeTableReadsIt() {
        for (said, written) in Self.shortPairs(words: ["a", "b", "c"], upTo: 4) {
            expectSame(said, written)
        }
        for (said, written) in Self.shortPairs(words: ["a", "b"], upTo: 5) {
            expectSame(said, written)
        }
    }

    @Test(arguments: [61, 63, 126])
    func aShortPairReadsTheSameAcrossTheEdgeOf64Words(after more: Int) {
        let dropped = Array(repeating: "x", count: more)
        for (said, written) in Self.shortPairs(words: ["a", "b"], upTo: 4) {
            expectSame(said + dropped, written)
            expectSame(said + dropped, written + ["x"])
        }
    }

    @Test(arguments: [1, 2, 3, 30, 400])
    func longTextsReadAsTheWholeTableReadsThem(vocabulary: Int) {
        var dice = Seeded(state: UInt64(vocabulary))
        func words(_ count: Int) -> [String] {
            (0..<count).map { _ in
                let word = "w\(Int.random(in: 0..<vocabulary, using: &dice))"
                return Bool.random(using: &dice) ? word : word.uppercased()
            }
        }
        for count in [1, 63, 64, 65, 127, 128, 129, 150] {
            let said = words(count)
            expectSame(said, said)
            expectSame(said, words(Int.random(in: 0...150, using: &dice)))
            expectSame(words(Int.random(in: 0...150, using: &dice)), said)
            let edited = said.flatMap { word in
                switch Int.random(in: 0..<20, using: &dice) {
                case 0: [String]()
                case 1: words(1)
                case 2: [word] + words(1)
                default: [word]
                }
            }
            expectSame(said, edited)
            expectSame(edited, said)
        }
    }

    @Test func wordsMatchAsTheirLowercaseStringsDo() {
        let words = [
            "Caf\u{E9}", "cafe\u{301}", "CAFE\u{301}", "cafe", "Stra\u{DF}e", "STRASSE", "strasse",
            "\u{130}stanbul", "istanbul", "i\u{307}stanbul", "Istanbul", "\u{131}stanbul",
            "\u{39F}\u{394}\u{39F}\u{3A3}", "\u{3BF}\u{3B4}\u{3BF}\u{3C2}",
            "\u{3BF}\u{3B4}\u{3BF}\u{3C3}", "\u{212A}", "k", "K", "\u{FB01}n", "fin", "\u{1F44B}",
            "\u{1F44B}\u{1F3FD}", "\u{4F60}\u{597D}", "?", ".",
        ]
        for said in words {
            for written in words { expectSame([said], [written]) }
        }
        expectSame(words, words.reversed())
        expectSame(words, words.map { $0.uppercased() })
    }

    @Test func aTextWithNoSpacesIsOneWord() {
        let text = String(repeating: "nospaces", count: 500)
        #expect(
            WordChanges(said: text, written: text.uppercased() + ".").segments == [
                Segment(kind: .kept, text: text.uppercased(), spaced: true),
                Segment(kind: .added, text: ".", spaced: false),
            ])
    }

    private func expectSame(
        _ said: [String], _ written: [String], sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let said = said.map(Self.token)
        let written = written.map(Self.token)
        #expect(
            WordChanges(said: said, written: written).segments
                == Self.wholeTable(said, written), sourceLocation: sourceLocation)
    }

    private static func token(_ text: String) -> WordChanges.Token {
        .init(text: text, spaced: text != "." && text != "?")
    }

    private static func shortPairs(
        words: [String], upTo length: Int
    ) -> [(said: [String], written: [String])] {
        var texts: [[String]] = [[]]
        var longest = texts
        for _ in 0..<length {
            longest = longest.flatMap { text in words.map { text + [$0] } }
            texts += longest
        }
        return texts.flatMap { said in texts.map { (said: said, written: $0) } }
    }

    private static func wholeTable(
        _ said: [WordChanges.Token], _ written: [WordChanges.Token]
    ) -> [Segment] {
        let heard = said.map { $0.text.lowercased() }
        let kept = written.map { $0.text.lowercased() }
        var lengths = Array(
            repeating: Array(repeating: 0, count: kept.count + 1), count: heard.count + 1)
        for i in heard.indices.reversed() {
            for j in kept.indices.reversed() {
                lengths[i][j] =
                    heard[i] == kept[j]
                    ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        var segments: [Segment] = []
        func add(_ kind: Segment.Kind, _ token: WordChanges.Token) {
            if let last = segments.last, last.kind == kind {
                segments[segments.count - 1] = Segment(
                    kind: kind, text: last.text + (token.spaced ? " " : "") + token.text,
                    spaced: last.spaced)
            } else {
                segments.append(Segment(kind: kind, text: token.text, spaced: token.spaced))
            }
        }
        var i = 0
        var j = 0
        while i < heard.count || j < kept.count {
            if i < heard.count, j < kept.count, heard[i] == kept[j] {
                add(.kept, written[j])
                i += 1
                j += 1
            } else if j == kept.count
                || (i < heard.count && lengths[i + 1][j] >= lengths[i][j + 1])
            {
                add(.removed, said[i])
                i += 1
            } else {
                add(.added, written[j])
                j += 1
            }
        }
        return segments
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
