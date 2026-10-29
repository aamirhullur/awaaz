import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct TodaySummaryTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()
    let locale = Locale(identifier: "en_US")

    /// Sunday 5 October 2025, midnight UTC.
    var day: Date {
        calendar.date(from: DateComponents(year: 2025, month: 10, day: 5))!
    }

    func at(_ hour: Int, _ minute: Int = 0, daysLater: Int = 0) -> Date {
        calendar.date(
            byAdding: DateComponents(day: daysLater, hour: hour, minute: minute), to: day)!
    }

    func row(
        _ text: String, at date: Date, seconds: Int = 10, app: String? = "Tern Pad",
        landed: Bool = true
    ) -> HistoryRow {
        HistoryRow(
            TakeRecord(
                startedAt: date, durationMs: seconds * 1000, rawText: text, finalText: text,
                mode: .dictate, appName: app,
                receipt: landed ? Receipt(appName: app, text: text) : nil))
    }

    func summary(
        _ rows: [HistoryRow], outcomes: [HistoryRow.ID: [FixOutcome]] = [:],
        records: [ReplacementRecord] = [], todayStats: TakeStats? = nil,
        weekStats: TakeStats? = nil, now: Date? = nil
    ) -> TodaySummary {
        TodaySummary(
            rows: rows, outcomes: outcomes, records: records, todayStats: todayStats,
            weekStats: weekStats, now: now ?? at(23, 50), calendar: calendar, locale: locale)
    }

    /// Stats over the day or the week holding `day`, as the store reads them.
    func stats(
        _ component: Calendar.Component, takes: Int, words: Int, seconds: Int = 0,
        busiest hour: Int = 0, notLanded: Int = 0, daysLater: Int = 0
    ) -> TakeStats {
        let interval = calendar.dateInterval(of: component, for: at(12, daysLater: daysLater))!
        var byHour = Array(repeating: 0, count: 24)
        byHour[hour] = takes
        return TakeStats(
            from: interval.start, to: interval.end, takes: takes, words: words,
            durationMs: seconds * 1000, takesByHour: byHour, notLanded: notLanded)
    }

    // MARK: The sentence

    @Test func aDayWithNothingSaidSaysSo() {
        let summary = summary([row("Earlier.", at: at(10, daysLater: -1))])
        #expect(summary.isEmpty)
        #expect(summary.headline == .init(lead: "Nothing said yet today", spoken: nil, tail: ""))
        #expect(summary.figures.isEmpty)
    }

    @Test func mostOfTheWordsWentToTheTopApp() {
        let summary = summary([
            row("one two three four five six", at: at(22)),
            row("one two", at: at(21), app: "Cvix"),
            row("one two three", at: at(20)),
        ])
        #expect(summary.words == 11)
        #expect(summary.topApp == "Tern Pad")
        #expect(summary.appCount == 2)
        #expect(
            summary.headline
                == .init(
                    lead: "Today you said ", spoken: "11 words", tail: ", most of them to T3 Code"))
    }

    @Test func oneAppHadAllOfThem() {
        let summary = summary([row("one two", at: at(22)), row("three", at: at(21))])
        #expect(summary.headline.tail == ", all of them to Tern Pad")
    }

    @Test func aTopAppWithHalfOrLessHadTheMost() {
        let summary = summary([
            row("one two", at: at(22), app: "Mail"),
            row("one", at: at(21), app: "Notes"),
            row("one", at: at(20), app: "Arc"),
        ])
        #expect(summary.headline.tail == ", the most to Mail")
    }

    @Test func oneWordIsSingular() {
        let summary = summary([row("Hello", at: at(22))])
        #expect(
            summary.headline
                == .init(lead: "Today you said ", spoken: "1 word", tail: ", to Tern Pad"))
    }

    @Test func noKnownAppLeavesTheAppOut() {
        let summary = summary([row("one two", at: at(22), app: nil)])
        #expect(summary.topApp == nil)
        #expect(summary.headline == .init(lead: "Today you said ", spoken: "2 words", tail: ""))
    }

    @Test func aTieGoesToTheAppWithMoreTakes() {
        let summary = summary([
            row("one two", at: at(22), app: "Mail"),
            row("one", at: at(21), app: "Notes"),
            row("two", at: at(20), app: "Notes"),
        ])
        #expect(summary.topApp == "Notes")
    }

    // MARK: The numbers

    @Test func theNumbersLineCountsTakesSpeedMissesAndWordsLearned() {
        let missed = row("four five six", at: at(21), seconds: 30, landed: false)
        let summary = summary(
            [row("one two three", at: at(22), seconds: 30), missed],
            records: [
                ReplacementRecord(
                    replacement: Replacement(spoken: "see vix", written: "cvix"), origin: .learned,
                    createdAt: at(14), appName: "Cvix")
            ])
        #expect(summary.wordsPerMinute == 6)
        #expect(summary.notLanded == 1)
        #expect(
            summary.figures == [
                .init(value: "2", label: "takes"), .init(value: "6", label: "wpm"),
                .init(value: "1", label: "did not land"), .init(value: "1", label: "word learned"),
            ])
    }

    @Test func theDaysNumbersComeFromTheStatsWhenTheListIsShort() {
        // 300 takes today, of which the history lists only the newest.
        let summary = summary(
            [row("one two", at: at(22), seconds: 60), row("three", at: at(21), landed: false)],
            todayStats: stats(.day, takes: 300, words: 1500, seconds: 600, notLanded: 4))
        #expect(summary.takeCount == 300)
        #expect(summary.takes.count == 2)
        #expect(summary.words == 1500)
        #expect(summary.wordsPerMinute == 150)
        #expect(summary.notLanded == 4)
        #expect(summary.headline.spoken == "1,500 words")
        #expect(summary.headline.tail == ", the most to Tern Pad")
        #expect(summary.figures.first == .init(value: "300", label: "takes"))
        #expect(summary.figures[2] == .init(value: "4", label: "did not land"))
    }

    @Test func statsFromAnotherDayAreLeftAside() {
        let summary = summary(
            [row("one two", at: at(22))],
            todayStats: stats(.day, takes: 300, words: 1500, daysLater: -1))
        #expect(summary.takeCount == 1)
        #expect(summary.words == 2)
    }

    @Test func noSpeakingLeavesWordsPerMinuteOut() {
        let summary = summary([row("one", at: at(22), seconds: 0)])
        #expect(summary.wordsPerMinute == nil)
        #expect(summary.figures.map(\.label) == ["take", "did not land", "words learned"])
    }

    @Test func aTakeWithoutAReceiptDidNotLand() {
        #expect(row("a", at: at(1), landed: false).didNotLand)
        #expect(!row("a", at: at(1)).didNotLand)
    }

    // MARK: Learning

    @Test func onlyRulesLearnedTodayAreListedNewestFirst() {
        let records = [
            ReplacementRecord(
                replacement: Replacement(spoken: "flicker", written: "Flickr"), origin: .learned,
                createdAt: at(9), appName: "Tern Pad"),
            ReplacementRecord(
                replacement: Replacement(spoken: "see vix", written: "cvix"), origin: .learned,
                createdAt: at(14), appName: nil),
            ReplacementRecord(
                replacement: Replacement(spoken: "old", written: "Old"), origin: .learned,
                createdAt: at(14, daysLater: -1)),
            ReplacementRecord(
                replacement: Replacement(spoken: "typed", written: "Typed"), origin: .typed,
                createdAt: at(15)),
        ]
        let learned = summary([], records: records).learned
        #expect(learned.map(\.heard) == ["see vix", "flicker"])
        #expect(learned.map(\.origin) == ["From your fix", "From your fix in Tern Pad"])
    }

    @Test func aTakeWhoseFixLearnedOrAddedAWordTaughtOne() {
        let taught = row("a", at: at(22))
        let added = row("b", at: at(21))
        let plain = row("c", at: at(20))
        let summary = summary(
            [taught, added, plain],
            outcomes: [
                taught.id: [FixOutcome(takeID: taught.id, kind: .learned, pasted: "x", typed: "y")],
                added.id: [FixOutcome(takeID: added.id, kind: .addedWord, pasted: "x", typed: "y")],
                plain.id: [
                    FixOutcome(takeID: plain.id, kind: .everydayWords, pasted: "x", typed: "y")
                ],
            ])
        #expect(summary.taughtAWord(taught))
        #expect(summary.taughtAWord(added))
        #expect(!summary.taughtAWord(plain))
    }

    // MARK: The list

    @Test func theListHoldsEveryTakeOfTheDayAndNoneOfAnother() {
        let today = (0..<12).map { row("take \($0)", at: at(22 - $0)) }
        let yesterday = row("older", at: at(20, daysLater: -1))
        #expect(summary(today + [yesterday]).takes.map(\.id) == today.map(\.id))
    }

    // MARK: The trace

    @Test func theTraceRunsFromNineToOneAndMarksEveryFourHours() {
        let span = TodaySpan(rows: [row("a", at: at(12))], now: at(23, 50), calendar: calendar)
        #expect(span.start == at(9))
        #expect(span.end == at(1, daysLater: 1))
        #expect(span.marks == [at(9), at(13), at(17), at(21), at(1, daysLater: 1)])
        #expect(span.fraction(of: at(17)) == 0.5)
    }

    @Test func anEarlyTakeWidensTheTrace() {
        let span = TodaySpan(rows: [row("a", at: at(6, 40))], now: at(12), calendar: calendar)
        #expect(span.start == at(6))
        #expect(span.end == at(1, daysLater: 1))
        #expect(span.marks.count <= TodaySpan.labelGaps + 1)
    }

    // MARK: The week

    @Test func theWeekCountsFromMonday() {
        // Sunday's week runs from Monday 29 September.
        let rows = [
            row("one two", at: at(0, 30), seconds: 6),
            row("one two three", at: at(0, 10, daysLater: -2), seconds: 6),
            row("too old", at: at(10, daysLater: -7), seconds: 6),
        ]
        let week = summary(rows).week
        #expect(week.map(\.label) == ["Words", "Takes", "Busiest hour"])
        #expect(week[0].value == "5")
        #expect(week[1].value == "2")
        // The locale puts a narrow no-break space before AM.
        #expect(week[2].value.replacing("\u{202F}", with: " ") == "12 AM")
    }

    @Test func theWeekComesFromTheStatsBeyondTheListedTakes() {
        let rows = [row("one two", at: at(22)), row("three", at: at(9))]
        let weekStats = stats(.weekOfYear, takes: 720, words: 9000, busiest: 15)
        let week = summary(rows, weekStats: weekStats).week
        #expect(week.map(\.value).prefix(2) == ["9,000", "720"])
        #expect(week[2].value.replacing("\u{202F}", with: " ") == "3 PM")
    }

    @Test func weekStatsFromAnotherWeekFallBackToTheList() {
        let rows = [row("one two", at: at(22))]
        let lastWeek = stats(.weekOfYear, takes: 720, words: 9000, daysLater: -7)
        let week = summary(rows, weekStats: lastWeek).week
        #expect(week.map(\.value).prefix(2) == ["2", "1"])
    }

    @Test func anEmptyWeekInTheStatsListsNothing() {
        #expect(summary([], weekStats: stats(.weekOfYear, takes: 0, words: 0)).week.isEmpty)
    }

    @Test func theBusiestHourTakesTheEarliestOnATie() {
        let rows = [
            row("a", at: at(15)), row("b", at: at(9)), row("c", at: at(15, 30)),
            row("d", at: at(9, 10)),
        ]
        #expect(TodaySummary.busiestHour(of: rows, calendar: calendar) == 9)
        var counts = Array(repeating: 0, count: 24)
        counts[15] = 2
        counts[9] = 2
        #expect(TodaySummary.busiestHour(byHour: counts) == 9)
        #expect(TodaySummary.busiestHour(byHour: Array(repeating: 0, count: 24)) == nil)
    }

    @Test func theEyebrowNamesTheDay() {
        #expect(
            TodaySummary.dateLine(at(12), calendar: calendar, locale: Locale(identifier: "en_GB"))
                == "Sunday 5 October")
    }
}
