import AwaazMeetings
import Foundation
import Testing

@testable import Awaaz

// ADR 0017 D61
@MainActor @Suite struct NextCallTests {
    nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    nonisolated static let tuesdayAfternoon = calendar.date(
        from: DateComponents(year: 2026, month: 10, day: 6, hour: 13, minute: 35))!

    @Test(
        arguments: [
            (-10.0, "now"), (0, "now"), (0.2, "in 1 min"), (25, "in 25 min"),
            (90, "in 90 min"), (119, "in 119 min"), (120, "in 2 hr"), (175, "in 3 hr"),
            (620, "in 10 hr"),
            (1235, "tomorrow"), (2 * 1440, "Thursday"), (6 * 1440, "Monday"),
            (7 * 1440 - 5, "in 7 days"),
        ] as [(Double, String)])
    func theWaitIsShortAndClear(minutes: Double, wait: String) {
        #expect(
            NextCall.howSoon(
                Self.tuesdayAfternoon.addingTimeInterval(minutes * 60), from: Self.tuesdayAfternoon,
                calendar: Self.calendar) == wait)
    }

    @Test func fourPeopleAreNamedAndTheRestCounted() {
        let names = ["Nora", "Tom", "Lena", "Sam", "Nadia", "Wren", "Ines"]
        #expect(NextCall.with([]) == nil)
        #expect(NextCall.with(["Nora"]) == "With Nora")
        #expect(NextCall.with(Array(names.prefix(4))) == "With Nora, Tom, Lena, and Sam")
        #expect(NextCall.with(names) == "With Nora, Tom, Lena, Sam, and 3 more")
    }

    @Test(
        arguments: [
            (true, 3, "Awaaz will give this call its title and look for these 3 people in it."),
            (true, 1, "Awaaz will give this call its title and look for this person in it."),
            (true, 0, "Awaaz will give this call its title."),
            (false, 2, "Awaaz will look for these 2 people in it."),
        ] as [(Bool, Int, String)])
    func thePromiseIsOnlyWhatTheEventGives(titled: Bool, people: Int, promise: String) {
        #expect(NextCall.promise(titled: titled, people: people) == promise)
    }

    @Test func aMeetingIsShownWithTheNamesTheCallWillBeCheckedAgainst() {
        let event = CalendarEvent(
            title: " Roadmap\n review ", start: Self.tuesdayAfternoon,
            end: Self.tuesdayAfternoon.addingTimeInterval(1800),
            origin: .own,
            attendees: [
                CalendarEvent.Attendee(name: "Rowan Fairley", email: nil, isYou: true),
                CalendarEvent.Attendee(name: "Nora Lindqvist", email: nil),
                CalendarEvent.Attendee(name: "Studio 4B", email: nil, kind: .room),
            ], calendarID: "work")
        let meeting = NextCall.Meeting(event)
        #expect(meeting.title == "Roadmap review")
        #expect(meeting.people == ["Nora Lindqvist"])
        #expect(meeting.calendarID == "work" && meeting.start == Self.tuesdayAfternoon)
    }

    @Test func countsAreWords() {
        #expect(
            [0, 1, 6].map(NextCall.count) == [
                "No meetings", "1 meeting this week", "6 meetings this week",
            ])
    }

    // ADR 0017 D64
    @Test func theWaitingWavesBarsRiseInTurnAndRest() {
        let wave = Brand.WaitingWave.self
        #expect(wave.scale(of: 0, at: 0) == wave.rest)
        #expect(abs(wave.scale(of: 0, at: wave.period * wave.peak) - 1) < 0.001)
        #expect(wave.scale(of: 0, at: wave.period * 0.8) == wave.rest)
        #expect(
            abs(wave.scale(of: 1, at: wave.lag) - wave.scale(of: 0, at: 0)) < 0.001,
            "each bar follows the one before it")
    }
}
