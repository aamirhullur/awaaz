import AwaazCore
import AwaazStore
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

@Suite struct HistoryQuietGapTests {
    let calendar = Calendar.current
    /// Noon of a fixed day, so no pair below crosses midnight.
    var noon: Date {
        calendar.date(
            bySettingHour: 12, minute: 0, second: 0,
            of: Date(timeIntervalSinceReferenceDate: 800_000_000))!
    }

    func row(minutesAfterNoon minutes: Int, seconds: Int = 10) -> HistoryRow {
        HistoryRow(
            TakeRecord(
                startedAt: noon.addingTimeInterval(TimeInterval(minutes * 60)),
                durationMs: seconds * 1000, rawText: "hello", finalText: "Hello.",
                mode: .dictate, appBundleID: "com.apple.mail", appName: "Mail"))
    }

    @Test func anHourOrMoreIsNamedInHoursAndMinutes() throws {
        let earlier = row(minutesAfterNoon: 0, seconds: 60)
        let later = row(minutesAfterNoon: 396)
        let gap = try #require(HistoryQuietGap(from: earlier, to: later, calendar: calendar))
        #expect(gap.label == "6 h 35 m quiet")
        #expect(gap.id == later.id)
    }

    @Test func wholeHoursLeaveTheMinutesOut() throws {
        let gap = try #require(
            HistoryQuietGap(
                from: row(minutesAfterNoon: 0, seconds: 0), to: row(minutesAfterNoon: 120),
                calendar: calendar))
        #expect(gap.label == "2 h quiet")
    }

    @Test func theQuietRunsFromTheEndOfTheEarlierTake() {
        // An hour between the starts, but the earlier take spoke for a minute of it.
        #expect(
            HistoryQuietGap(
                from: row(minutesAfterNoon: 0, seconds: 60), to: row(minutesAfterNoon: 60),
                calendar: calendar) == nil)
    }

    @Test func underAnHourGetsNoRule() {
        #expect(
            HistoryQuietGap(
                from: row(minutesAfterNoon: 0), to: row(minutesAfterNoon: 59), calendar: calendar)
                == nil)
    }

    @Test func takesOnDifferentDaysGetNoRule() {
        #expect(
            HistoryQuietGap(
                from: row(minutesAfterNoon: -24 * 60), to: row(minutesAfterNoon: 0),
                calendar: calendar) == nil)
    }

    @Test func aDaysEntriesPutTheRuleBetweenTheTwoTakes() {
        let newest = row(minutesAfterNoon: 200)
        let middle = row(minutesAfterNoon: 30)
        let oldest = row(minutesAfterNoon: 0)
        let section = HistorySection(
            day: calendar.startOfDay(for: noon), title: "Today", rows: [newest, middle, oldest])
        let entries = section.entries(showingQuiet: true, calendar: calendar)
        #expect(entries.map(\.row?.id) == [newest.id, nil, middle.id, oldest.id])
        #expect(entries[1].id == "quiet." + newest.id.uuidString)
        #expect(
            section.entries(showingQuiet: false, calendar: calendar).map(\.row?.id)
                == [newest.id, middle.id, oldest.id])
    }

    @Test func theFilterMenuNamesAllAppsAndCountsTheRest() {
        #expect(HistoryChip(filter: .all, count: 6).menuTitle == "All apps")
        #expect(HistoryChip(filter: .app("Mail"), count: 2).menuTitle == "Mail (2)")
        #expect(HistoryChip(filter: .missed, count: 1).menuTitle == "Did not land (1)")
    }
}

@Suite struct HistoryHeardTests {
    @Test func caseAndPunctuationAloneAreNotADifference() {
        let changes = WordChanges(
            said: "remember to water the ferns", written: "Remember to water the ferns.")
        #expect(!HistoryHeard.differsInWords(changes))
    }

    @Test func aSwappedWordIsADifferenceAndIsStruckThrough() {
        let changes = WordChanges(
            said: "compare against flicker", written: "Compare against Flickr.")
        #expect(HistoryHeard.differsInWords(changes))
        let heard = HistoryHeard.heard(changes)
        #expect(String(heard.characters) == "Compare against flicker")
        let struck = heard.runs.filter { $0.strikethroughStyle != nil }
            .map { String(heard[$0.range].characters) }
        #expect(struck == ["flicker"])
    }
}
