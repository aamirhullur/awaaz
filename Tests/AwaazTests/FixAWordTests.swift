import AwaazCore
import Foundation
import Testing

@testable import Awaaz

@Suite struct FixAWordTests {
    static let text = "It has a lot of tech tips, and the tech tips are everywhere."

    /// The NSRange of the `occurrence`th (from 0) appearance of `words` in `text`.
    static func selection(of words: String, occurrence: Int = 0, in text: String = text) -> NSRange
    {
        var start = text.startIndex
        var found = text.startIndex..<text.startIndex
        for _ in 0...occurrence {
            guard let range = text.range(of: words, range: start..<text.endIndex) else { break }
            found = range
            start = range.upperBound
        }
        return NSRange(found, in: text)
    }

    @Test func onceFixesTheSelectedOccurrenceOnly() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips", occurrence: 1)))
        #expect(fix.heard == "tech tips")
        #expect(fix.written == "tech tips")
        fix.written = "tech debt"
        #expect(fix.fixedText == "It has a lot of tech tips, and the tech debt are everywhere.")
    }

    @Test func theFirstOccurrenceIsFixedWhenItIsTheOneSelected() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips")))
        fix.written = "tech debt"
        #expect(fix.fixedText == "It has a lot of tech debt, and the tech tips are everywhere.")
    }

    @Test func alwaysSavesWhatWasHeardAsTheSpokenForm() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips")))
        fix.written = " tech debt "
        #expect(fix.canAlways)
        #expect(fix.replacement == Replacement(spoken: "tech tips", written: "tech debt"))
    }

    @Test func whitespaceAroundTheSelectionStaysInTheText() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: " tech tips, ")))
        #expect(fix.heard == "tech tips,")
        fix.written = "tech debt,"
        #expect(fix.fixedText == "It has a lot of tech debt, and the tech tips are everywhere.")
    }

    @Test(arguments: [
        NSRange(location: 3, length: 0),
        NSRange(location: 2, length: 1),
        NSRange(location: 200, length: 4),
    ])
    func anEmptyOrOutOfRangeSelectionAllowsNothing(selection: NSRange) {
        #expect(FixAWord(text: Self.text, selection: selection) == nil)
    }

    @Test func aSelectionAcrossALineBreakAllowsNothing() {
        let text = "First line ends\nsecond line starts"
        #expect(
            FixAWord(text: text, selection: Self.selection(of: "ends\nsecond", in: text)) == nil)
    }

    @Test func theHeardWordsUnchangedAllowNeitherButton() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips")))
        #expect(!fix.canAlways)
        #expect(fix.replacement == nil)
        fix.written = " tech tips "
        #expect(!fix.canAlways)
        #expect(fix.replacement == nil)
        #expect(fix.fixedText == Self.text)
    }

    @Test func theFixedRangeCoversTheWrittenWordsInTheFixedText() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips", occurrence: 1)))
        fix.written = " technical debt "
        let range = try #require(fix.fixedRange)
        #expect(range == NSRange(location: 35, length: 14))
        #expect((fix.fixedText as NSString).substring(with: range) == "technical debt")
    }

    @Test func theFixedRangeFollowsAShorterWord() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips")))
        fix.written = "debt"
        let range = try #require(fix.fixedRange)
        #expect((fix.fixedText as NSString).substring(with: range) == "debt")
        #expect(fix.fixedText == "It has a lot of debt, and the tech tips are everywhere.")
    }

    @Test func noFixMarksNothing() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips")))
        #expect(fix.fixedRange == nil)
        fix.written = "  "
        #expect(fix.fixedRange == nil)
    }

    @Test func blankWrittenWordsAllowNeitherButton() throws {
        var fix = try #require(
            FixAWord(text: Self.text, selection: Self.selection(of: "tech tips")))
        fix.written = "   "
        #expect(!fix.canAlways)
        #expect(fix.replacement == nil)
        #expect(fix.fixedText == Self.text)
    }
}
