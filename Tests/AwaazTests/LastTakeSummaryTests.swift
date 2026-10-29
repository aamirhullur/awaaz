import Testing

@testable import Awaaz

@Suite struct LastTakeSummaryTests {
    /// A width in characters stands in for the menu font's points.
    static func fits(_ characters: Int) -> (String) -> Bool {
        { $0.count <= characters }
    }

    @Test func theHeaderNamesTheTimeAndTheApp() {
        let summary = LastTakeSummary(time: "09:38", app: "Mail", text: "Thanks.")
        #expect(summary.header == "Last take, 09:38 in Mail")
    }

    @Test(arguments: [nil, ""])
    func anUnknownAppLeavesItOut(app: String?) {
        #expect(
            LastTakeSummary(time: "9:38 AM", app: app, text: "Hi.").header == "Last take, 9:38 AM")
    }

    @Test func aShortTakeShowsWhole() {
        let text = "Can you send the invoice to Priya by Friday?"
        #expect(LastTakeSummary.firstLine(of: text, fits: Self.fits(60)) == text)
    }

    @Test func aLineThatJustFitsIsNotCut() {
        let text = String(repeating: "a", count: 60)
        #expect(LastTakeSummary.firstLine(of: text, fits: Self.fits(60)) == text)
    }

    @Test func aLongTakeIsCutAtAWordWithThreePeriods() {
        let text =
            "Can you send the invoice to Priya by Friday and copy me on it? Thanks, and see you then."
        let line = LastTakeSummary.firstLine(of: text, fits: Self.fits(60))
        #expect(line == "Can you send the invoice to Priya by Friday and copy me...")
        #expect(line.count <= 60)
    }

    @Test func theCutIsAsWideAsTheMenuAllows() {
        let text = "Okay, so I am testing using my AirPods right now. Um, check the output."
        let line = LastTakeSummary.firstLine(of: text, fits: Self.fits(42))
        #expect(line == "Okay, so I am testing using my AirPods...")
        #expect(line.count <= 42)
    }

    @Test func punctuationBeforeTheCutIsDropped() {
        let text = "Can we do Thursday instead? I have the doctor on Wednesday."
        #expect(
            LastTakeSummary.firstLine(of: text, fits: Self.fits(30))
                == "Can we do Thursday instead...")
    }

    @Test func aFirstWordTooWideIsCutByCharacter() {
        let text = "Antidisestablishmentarianism again"
        let line = LastTakeSummary.firstLine(of: text, fits: Self.fits(12))
        #expect(line == "Antidises...")
        #expect(line.count <= 12)
    }

    @Test func onlyTheFirstLineWithWordsIsShown() {
        let text = "\n  Dear Priya,  \nThe invoice is attached."
        #expect(LastTakeSummary.firstLine(of: text, fits: Self.fits(60)) == "Dear Priya,")
    }

    @Test func theMenuMeasureCutsALongLine() {
        let text = String(repeating: "word ", count: 40)
        let line = LastTakeSummary.firstLine(of: text, fits: LastTakeSummary.fitsTheMenu)
        #expect(line.hasSuffix("..."))
        #expect(LastTakeSummary.fitsTheMenu(line))
        #expect(line.count < text.count)
    }

    @Test func aRowGivesItsTimeAppAndText() {
        let row = HistoryRowTests.row(finalText: "Pushing the fix now.", appName: "Slack")
        let summary = LastTakeSummary(row)
        #expect(summary.header == "Last take, \(row.time) in Slack")
        #expect(summary.firstLine == "Pushing the fix now.")
    }
}
