import AwaazMeetings
import Testing

@testable import Awaaz

// ADR 0017 D22
@MainActor @Suite struct MeetingExcerptTests {
    static func line(
        _ track: Track, at start: Double, _ text: String, phrase: Int? = nil
    ) -> HeardLine {
        HeardLine(
            track: track, start: start, end: start + 2, words: [], text: text, level: 0.3,
            phrase: phrase)
    }

    @Test func theLinesOfOnePhraseShowAsOneRowOnItsTrack() {
        var excerpt = MeetingExcerpt()
        excerpt.add([Self.line(.call, at: 1, "so the plan", phrase: 4)])
        excerpt.add([Self.line(.you, at: 3, "right", phrase: 4)])
        excerpt.add([Self.line(.call, at: 13, "is to ship friday", phrase: 4)])
        excerpt.add([Self.line(.call, at: 20, "any questions", phrase: 5)])
        excerpt.add([Self.line(.call, at: 24, "no phrase"), Self.line(.call, at: 25, "given")])
        #expect(
            excerpt.rows.map(\.content) == [
                .line(.call, "so the plan is to ship friday"), .line(.you, "right"),
                .line(.call, "any questions"), .line(.call, "no phrase"), .line(.call, "given"),
            ])
    }

    @Test func rowsStayInTimeOrderAndEveryRowIsKept() {
        var excerpt = MeetingExcerpt()
        excerpt.add([Self.line(.call, at: 10, "ten"), Self.line(.you, at: 2, "two")])
        excerpt.add(dictationAt: 6)
        excerpt.add([Self.line(.call, at: 14, "fourteen"), Self.line(.you, at: 12, "twelve")])
        #expect(
            excerpt.rows.map(\.content) == [
                .line(.you, "two"), .dictation, .line(.call, "ten"), .line(.you, "twelve"),
                .line(.call, "fourteen"),
            ])
        excerpt.add((1...600).map { Self.line(.you, at: 20 + Double($0), "later") })
        #expect(excerpt.rows.count == 605)
        #expect(excerpt.rows.first?.content == .line(.you, "two"))
        #expect(excerpt.rows.map(\.start) == excerpt.rows.map(\.start).sorted())
    }

    @Test func dictationsInARowShowOneDivider() {
        var excerpt = MeetingExcerpt()
        excerpt.add([Self.line(.call, at: 1, "one")])
        excerpt.add(dictationAt: 4)
        excerpt.add(dictationAt: 7)
        excerpt.add([Self.line(.call, at: 9, "nine")])
        excerpt.add(dictationAt: 3.5)
        #expect(
            excerpt.rows.map(\.content) == [
                .line(.call, "one"), .dictation, .line(.call, "nine"),
            ])
        excerpt.add([Self.line(.you, at: 5, "five")])
        excerpt.add(dictationAt: 6)
        #expect(
            excerpt.rows.map(\.content) == [
                .line(.call, "one"), .dictation, .line(.you, "five"), .dictation,
                .line(.call, "nine"),
            ])
    }

    @Test func aMarkFlagsTheLatestLineBegunByThenEvenOneHeardLater() throws {
        var excerpt = MeetingExcerpt()
        excerpt.add([Self.line(.call, at: 1, "one")])
        excerpt.add(dictationAt: 5)
        excerpt.mark(at: 6)
        let one = try #require(excerpt.rows.first)
        #expect(excerpt.flagged == [one.id])
        excerpt.add([Self.line(.you, at: 5.5, "said before the mark, heard after")])
        let later = try #require(excerpt.rows.last)
        #expect(excerpt.flagged == [later.id])
    }

    @Test func aMarkBeforeEveryLineFlagsNothingAndAMarkStaysOnItsLine() throws {
        var excerpt = MeetingExcerpt()
        excerpt.mark(at: 0.5)
        excerpt.add([Self.line(.call, at: 1, "one")])
        #expect(excerpt.flagged.isEmpty)
        excerpt.add([Self.line(.call, at: 3, "three")])
        excerpt.mark(at: 3.5)
        let three = try #require(excerpt.rows.last)
        for start in stride(from: 5.0, through: 505, by: 2) {
            excerpt.add([Self.line(.call, at: start, "later")])
        }
        #expect(excerpt.flagged == [three.id], "its line is still in the panel")
    }
}
