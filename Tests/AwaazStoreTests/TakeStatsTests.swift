import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

@Suite struct TakeStatsTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Monday 29 September 2025, midnight UTC: the start of a week.
    var monday: Date {
        calendar.date(from: DateComponents(year: 2025, month: 9, day: 29))!
    }

    var week: DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: monday)!
    }

    func at(day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(byAdding: DateComponents(day: day, hour: hour, minute: minute), to: monday)!
    }

    func take(_ text: String, at date: Date, ms: Int = 1000, landed: Bool = true) -> TakeRecord {
        TakeRecord(
            startedAt: date, durationMs: ms, rawText: text, finalText: text, mode: .dictate,
            appName: "Notes", receipt: landed ? Receipt(appName: "Notes", text: text) : nil)
    }

    func withStore(_ body: (TakeStore) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            try body(try TakeStore(directory: directory, custody: InMemoryKeyCustody()))
        }
    }

    @Test func anEmptySpanCountsNothing() throws {
        try withStore { store in
            let stats = try store.stats(from: week.start, to: week.end, calendar: calendar)
            #expect(stats == TakeStats(from: week.start, to: week.end))
            #expect(stats.covers(week.start))
            #expect(!stats.covers(week.end))
        }
    }

    @Test func theWeekRunsFromMondayMidnightUpToTheNextMonday() throws {
        try withStore { store in
            let takes = [
                take("first of the week", at: week.start, ms: 2000),
                take("one two", at: at(day: 3, 9, 30), ms: 3000),
                take("last moment", at: week.end.addingTimeInterval(-1), ms: 4000),
                take("the Sunday before", at: week.start.addingTimeInterval(-1)),
                take("the next Monday", at: week.end),
            ]
            for take in takes {
                try store.save(take, audioData: nil)
            }
            let stats = try store.stats(from: week.start, to: week.end, calendar: calendar)
            #expect(stats.takes == 3)
            #expect(stats.words == 8)
            #expect(stats.durationMs == 9000)
            var hours = Array(repeating: 0, count: 24)
            hours[0] = 1
            hours[9] = 1
            hours[23] = 1
            #expect(stats.takesByHour == hours)
            #expect(stats.notLanded == 0)
        }
    }

    @Test func wordsSplitOnAnyWhitespace() throws {
        try withStore { store in
            let text = "  one\ttwo\nthree\u{00A0}four  "
            try store.save(take(text, at: at(day: 1, 10)), audioData: nil)
            let stats = try store.stats(from: week.start, to: week.end, calendar: calendar)
            #expect(stats.words == 4)
        }
    }

    @Test func onlyATakeWithTextAndNoReceiptDidNotLand() throws {
        try withStore { store in
            let missed = take("never pasted", at: at(day: 2, 11), landed: false)
            let blank = take(" \n\u{00A0}", at: at(day: 2, 12), landed: false)
            let landed = take("pasted", at: at(day: 2, 13))
            let pastedAgain = take("pasted later", at: at(day: 2, 14), landed: false)
            for take in [missed, blank, landed, pastedAgain] {
                try store.save(take, audioData: nil)
            }
            try store.update(id: pastedAgain.id, receipt: Receipt(appName: "Notes", text: "x"))
            let stats = try store.stats(from: week.start, to: week.end, calendar: calendar)
            #expect(stats.takes == 4)
            #expect(stats.notLanded == 1)
            #expect(!TakeStats.didNotLand(finalText: " \n", hasReceipt: false))
            #expect(TakeStats.didNotLand(finalText: "a", hasReceipt: false))
            #expect(!TakeStats.didNotLand(finalText: "a", hasReceipt: true))
        }
    }

    @Test func countsEveryTakeOfTheSpanNotOnlyTheNewest() throws {
        try withStore { store in
            for index in 0..<250 {
                try store.save(
                    take("a b", at: at(day: 4, 8).addingTimeInterval(Double(index) * 60)),
                    audioData: nil)
            }
            let day = calendar.dateInterval(of: .day, for: at(day: 4, 12))!
            let stats = try store.stats(from: day.start, to: day.end, calendar: calendar)
            #expect(stats.takes == 250)
            #expect(stats.words == 500)
            #expect(stats.takesByHour[8] == 60)
            #expect(stats.takesByHour[12] == 10)
        }
    }

    @Test func hoursFollowTheCalendarsTimeZone() throws {
        try withStore { store in
            try store.save(take("a", at: at(day: 1, 10)), audioData: nil)
            var kolkata = calendar
            kolkata.timeZone = TimeZone(identifier: "Asia/Kolkata")!
            let stats = try store.stats(from: week.start, to: week.end, calendar: kolkata)
            #expect(stats.takesByHour[15] == 1)
        }
    }
}
