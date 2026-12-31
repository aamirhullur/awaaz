import Testing

@testable import Awaaz
@testable import AwaazMeetings
@testable import AwaazSpeakers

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

// ADR 0017 D45
@MainActor @Suite struct MeetingExcerptNamingTests {
    typealias Mark = MeetMarks.Mark

    private func line(_ track: Track, at start: Double, phrase: Int? = nil) -> HeardLine {
        HeardLine(
            track: track, start: start, end: start + 2, words: [], text: "words", level: 0.3,
            phrase: phrase)
    }

    @Test func aCallRowTakesTheNameMarkedOverItAndYourRowsNone() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 1), line(.you, at: 4), line(.call, at: 7)])
        let marks = MeetMarks([
            Mark(name: "Tamsin Rook", start: 1.4, end: 3.4),
            Mark(name: "Odile Fenwick", start: 4, end: 9.4),
        ])
        let named1 = excerpt.name(by: marks)
        #expect(named1)
        #expect(excerpt.rows.map(\.speaker) == ["Tamsin Rook", nil, "Odile Fenwick"])
        let again = excerpt.name(by: marks)
        #expect(!again, "naming again changes nothing")
    }

    @Test func aRowNamedLaterChangesInPlaceAndKeepsItsNameWhenMarksGoQuiet() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 1)])
        let id = excerpt.rows[0].id
        let named2 = excerpt.name(by: MeetMarks([]))
        #expect(!named2)
        #expect(excerpt.rows[0].speaker == nil)
        let named3 = excerpt.name(by: MeetMarks([Mark(name: "Bram Kessler", start: 1, end: 3)]))
        #expect(named3)
        #expect(excerpt.rows.map(\.id) == [id])
        #expect(excerpt.rows[0].speaker == "Bram Kessler")
        let named4 = excerpt.name(by: MeetMarks([Mark(name: "Bram Kessler", start: 1, end: 1.2)]))
        #expect(!named4)
        #expect(
            excerpt.rows[0].speaker == "Bram Kessler", "too little to name is no reason to unname")
        let named5 = excerpt.name(by: MeetMarks([Mark(name: "Juno Achterberg", start: 1, end: 3)]))
        #expect(named5)
        #expect(excerpt.rows[0].speaker == "Juno Achterberg")
    }

    @Test func aNameOnlyAnOpenTurnGaveGoesWhenTheTurnEndsBeforeTheRow() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 1), line(.call, at: 7)])
        let ids = excerpt.rows.map(\.id)
        let opened = excerpt.name(
            by: MeetMarks([Mark(name: "Odile Fenwick", start: 1, end: 10, open: true)]))
        #expect(opened)
        #expect(excerpt.rows.map(\.speaker) == ["Odile Fenwick", "Odile Fenwick"])
        let ended = excerpt.name(by: MeetMarks([Mark(name: "Odile Fenwick", start: 1, end: 3.5)]))
        #expect(ended)
        #expect(excerpt.rows.map(\.id) == ids)
        #expect(
            excerpt.rows.map(\.speaker) == ["Odile Fenwick", nil],
            "her turn ran to now only until Meet said it ended at 3.5 s")
    }

    @Test func aRowInsideATurnKeepsItsNameWhenTheTurnEnds() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 1)])
        _ = excerpt.name(
            by: MeetMarks([Mark(name: "Odile Fenwick", start: 0.5, end: 2.6, open: true)]))
        #expect(excerpt.rows[0].speaker == "Odile Fenwick")
        _ = excerpt.name(by: MeetMarks([Mark(name: "Odile Fenwick", start: 0.5, end: 4)]))
        #expect(excerpt.rows[0].speaker == "Odile Fenwick")
        let again = excerpt.name(by: MeetMarks([Mark(name: "Odile Fenwick", start: 0.5, end: 0.9)]))
        #expect(!again)
        #expect(
            excerpt.rows[0].speaker == "Odile Fenwick",
            "an ended turn's name stays, never back to none")
    }

    @Test func aRowGoesBackToItsNameFromEndedTurnsWhenAnOpenTurnOverItEndsBeforeIt() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 1)])
        let tamsin = Mark(name: "Tamsin Rook", start: 1, end: 1.8)
        _ = excerpt.name(by: MeetMarks([tamsin]))
        #expect(excerpt.rows[0].speaker == "Tamsin Rook")
        _ = excerpt.name(
            by: MeetMarks([tamsin, Mark(name: "Odile Fenwick", start: 1.8, end: 3.5, open: true)]))
        #expect(excerpt.rows[0].speaker == "Odile Fenwick")
        _ = excerpt.name(by: MeetMarks([tamsin, Mark(name: "Odile Fenwick", start: 1.8, end: 2)]))
        #expect(excerpt.rows[0].speaker == "Tamsin Rook")
    }

    // ADR 0013 D457
    @Test func aRowAnOpenTurnOverlapsTakesNoNameFromEndedTurnsUntilItEnds() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 8)])
        let odile = Mark(name: "Odile Fenwick", start: 0, end: 9.1)
        _ = excerpt.name(
            by: MeetMarks([odile, Mark(name: "Tamsin Rook", start: 9, end: 12, open: true)]))
        #expect(excerpt.rows[0].speaker == nil, "Tamsin's open turn covers half the line")
        _ = excerpt.name(by: MeetMarks([odile, Mark(name: "Tamsin Rook", start: 9, end: 12)]))
        #expect(
            excerpt.rows[0].speaker == nil,
            "both turns ended, the line is still too evenly split to name")
    }

    @Test func aPhraseHeardInPiecesIsNamedOverItsWholeSpan() {
        var excerpt = MeetingExcerpt()
        excerpt.add([line(.call, at: 1, phrase: 3)])
        excerpt.add([line(.call, at: 3, phrase: 3)])
        #expect(excerpt.rows.count == 1 && excerpt.rows[0].end == 5)
        _ = excerpt.name(by: MeetMarks([Mark(name: "Wren Halloway", start: 2.5, end: 5)]))
        #expect(excerpt.rows[0].speaker == "Wren Halloway")
    }

    // ADR 0016 D25
    @Test func aHeldRowItsPhraseGoesOnFollowsItsWindowsAgainUntilTheyHaveRun() {
        var excerpt = MeetingExcerpt()
        var live = LiveVoices()
        excerpt.add([line(.call, at: 1, phrase: 3)])
        live.take(FakeVoices.window(through: 3, from: 1, speaker: 0))
        live.take(FakeVoices.window(through: 13, from: 13, speaker: nil))
        let labelled = excerpt.label(by: live)
        #expect(labelled)
        #expect(excerpt.rows[0].voice == LiveSpeakers.Label(speaker: 1, holds: true))
        excerpt.add([line(.call, at: 3, phrase: 3)])
        #expect(
            excerpt.rows[0].voice == LiveSpeakers.Label(speaker: 1, holds: false),
            "no window has run over the end its phrase added")
        live.take(FakeVoices.window(through: 15, from: 15, speaker: nil))
        let relabelled = excerpt.label(by: live)
        #expect(relabelled)
        #expect(excerpt.rows[0].voice == LiveSpeakers.Label(speaker: 1, holds: true))
    }

    @Test func onlyTheLatestCallRowsAreNamedAgain() {
        var excerpt = MeetingExcerpt()
        excerpt.add((0..<40).map { line(.call, at: Double($0) * 3) })
        _ = excerpt.name(by: MeetMarks([Mark(name: "Tamsin Rook", start: 0, end: 120)]))
        #expect(excerpt.rows.filter { $0.speaker == nil }.count == 40 - MeetMarks.lagLines)
        #expect(excerpt.rows.suffix(MeetMarks.lagLines).allSatisfy { $0.speaker == "Tamsin Rook" })
    }
}
