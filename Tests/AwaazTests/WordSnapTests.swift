import Foundation
import Testing

@testable import Awaaz

@Suite struct WordSnapTests {
    static let text = "It has a lot of tech tips, and I don't know."

    /// The text `range` selects in `text`.
    static func words(_ range: NSRange, in text: String = text) -> String {
        (text as NSString).substring(with: range)
    }

    /// The range of `part` in `text`, moved by `start` and `end` characters at either end.
    static func selection(
        of part: String, start: Int = 0, end: Int = 0, in text: String = text
    ) -> NSRange {
        let found = (text as NSString).range(of: part)
        return NSRange(location: found.location + start, length: found.length - start + end)
    }

    @Test func aDragFromMidWordToMidWordSelectsBothWholeWords() {
        let snapped = WordSnap.range(Self.selection(of: "ch ti"), in: Self.text)
        #expect(Self.words(snapped) == "tech tips")
    }

    @Test func wholeWordsStayAsTheyAre() {
        let selection = Self.selection(of: "tech tips")
        #expect(WordSnap.range(selection, in: Self.text) == selection)
    }

    @Test func whitespaceAtEitherEndIsDropped() {
        let snapped = WordSnap.range(Self.selection(of: " and I "), in: Self.text)
        #expect(Self.words(snapped) == "and I")
    }

    @Test func punctuationBesideTheWordsIsLeftAsSelected() {
        #expect(
            Self.words(WordSnap.range(Self.selection(of: "ech tips,"), in: Self.text))
                == "tech tips,")
        #expect(Self.words(WordSnap.range(Self.selection(of: "ips"), in: Self.text)) == "tips")
    }

    @Test func anApostropheInsideAWordKeepsTheWordWhole() {
        #expect(Self.words(WordSnap.range(Self.selection(of: "'t"), in: Self.text)) == "don't")
        #expect(Self.words(WordSnap.range(Self.selection(of: "do"), in: Self.text)) == "don't")
    }

    @Test func aTypographicApostropheCountsToo() {
        let text = "I don\u{2019}t know"
        let snapped = WordSnap.range(Self.selection(of: "t k", in: text), in: text)
        #expect(Self.words(snapped, in: text) == "don\u{2019}t know")
    }

    @Test func aQuoteAtAWordsEdgeIsNotPartOfIt() {
        let text = "say 'tech tips' again"
        let snapped = WordSnap.range(Self.selection(of: "ch ti", in: text), in: text)
        #expect(Self.words(snapped, in: text) == "tech tips")
    }

    @Test func unitsBeyondASCIIAreCountedInUTF16() {
        let text = "caf\u{E9} au lait, na\u{EF}ve \u{1F600} words"
        let snapped = WordSnap.range(Self.selection(of: "f\u{E9} a", in: text), in: text)
        #expect(Self.words(snapped, in: text) == "caf\u{E9} au")
        let later = WordSnap.range(Self.selection(of: "ords", in: text), in: text)
        #expect(Self.words(later, in: text) == "words")
    }

    @Test func aSelectionOfOnlyWhitespaceBecomesEmpty() {
        let selection = Self.selection(of: " ")
        #expect(WordSnap.range(selection, in: Self.text) == NSRange(location: 2, length: 0))
    }

    @Test(arguments: [
        NSRange(location: 3, length: 0),
        NSRange(location: 200, length: 4),
    ])
    func anEmptyOrOutOfRangeSelectionIsUnchanged(selection: NSRange) {
        #expect(WordSnap.range(selection, in: Self.text) == selection)
    }

    @Test func theTextsEndsAreReached() {
        let text = "tech tips"
        let snapped = WordSnap.range(NSRange(location: 1, length: 6), in: text)
        #expect(snapped == NSRange(location: 0, length: 9))
    }
}
