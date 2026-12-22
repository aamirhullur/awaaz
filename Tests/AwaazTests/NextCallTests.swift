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
        #expect(NextCall.with([], unnamed: 0) == nil)
        #expect(NextCall.with(["Nora"], unnamed: 0) == "With Nora")
        #expect(
            NextCall.with(Array(names.prefix(4)), unnamed: 0) == "With Nora, Tom, Lena, and Sam")
        #expect(NextCall.with(names, unnamed: 0) == "With Nora, Tom, Lena, Sam, and 3 more")
        #expect(NextCall.with(names, unnamed: 2) == "With Nora, Tom, Lena, Sam, and 5 more")
        #expect(NextCall.with(["Nora"], unnamed: 2) == "With Nora and 2 more")
        #expect(NextCall.with([], unnamed: 1) == "With 1 guest")
        #expect(NextCall.with([], unnamed: 3) == "With 3 guests")
    }

    @Test func turningACalendarOffIsAdvisedOnlyForAnOverlapAcrossCalendars() {
        let why =
            "With two at one time, Awaaz may not know which one your call is, and then gives it no title."
        #expect(NextCall.overlapping(acrossCalendars: false).words?.note == why)
        #expect(
            NextCall.overlapping(acrossCalendars: true).words?.note
                == why + " Turning off a calendar you do not need can help.")
    }

    @Test func noCallsIsSaidOnlyOfTheCalendarsThatAreOnWhenOneThatIsOffHasThem() {
        let title = NextCall.onlyInCalendarsOff.words?.title
        #expect(title == "No calls in the calendars that are on")
        #expect(NextCall.nothingAhead.words?.title == "No calls in the next 7 days")
    }

    @Test(
        arguments: [
            (
                true, "Nora", 1,
                "If you keep this call, Awaaz gives it this title and Nora's name."
            ),
            (
                true, nil, 3,
                "If you keep this call, Awaaz gives it this title, and can suggest who is who after it."
            ),
            (true, nil, 0, "If you keep this call, Awaaz gives it this title."),
            (false, "Nora", 1, "If you keep this call, Awaaz names Nora in it."),
            (
                false, nil, 2,
                "If you keep this call, Awaaz can suggest who is who after it."
            ),
            (false, nil, 0, "This meeting has no title and names no one yet."),
        ] as [(Bool, String?, Int, String)])
    func thePromiseIsOnlyWhatTheEventGives(
        titled: Bool, invited: String?, people: Int, promise: String
    ) {
        #expect(NextCall.promise(titled: titled, invited: invited, people: people) == promise)
    }

    static func meeting(
        with others: [String], linked: Bool = true, unnamed: [CalendarEvent.Attendee] = []
    ) -> NextCall.Meeting {
        let you = CalendarEvent.Attendee(name: "Rowan Fairley", email: nil, isYou: true)
        let named = others.map { CalendarEvent.Attendee(name: $0, email: nil) }
        let left = [
            CalendarEvent.Attendee(name: "Sam Reyes", email: nil, response: .declined),
            CalendarEvent.Attendee(name: "Studio 4B", email: nil, kind: .room),
        ]
        return NextCall.Meeting(
            CalendarEvent(
                title: " Roadmap\n review ", start: tuesdayAfternoon,
                end: tuesdayAfternoon.addingTimeInterval(1800), origin: .own,
                url: linked ? URL(string: "https://meet.google.com/abc-defg-hij") : nil,
                attendees: [you] + named + unnamed + left, calendarID: "work"))
    }

    @Test func aMeetingIsShownWithThePeopleComingToIt() {
        let meeting = Self.meeting(with: ["Nora Lindqvist"])
        #expect(meeting.title == "Roadmap review")
        #expect(meeting.people == ["Nora Lindqvist"], "Sam Reyes declined")
        #expect(meeting.unnamed == 0, "a room is no guest")
        #expect(meeting.calendarID == "work" && meeting.start == Self.tuesdayAfternoon)
    }

    @Test func guestsWithNoNameAreCountedBesideTheOnesNamed() {
        let meeting = Self.meeting(
            with: ["Nora Lindqvist"],
            unnamed: [
                CalendarEvent.Attendee(name: nil, email: "pell@mailbox.example"),
                CalendarEvent.Attendee(
                    name: "Design list", email: "design@fernwood.example", kind: .group),
            ])
        #expect(meeting.people == ["Nora Lindqvist"] && meeting.unnamed == 2)
        #expect(meeting.invited == nil)
    }

    @Test func onlyTheOnePersonACallIsNamedAfterIsPromised() {
        #expect(Self.meeting(with: ["Nora Lindqvist"]).invited == "Nora Lindqvist")
        #expect(Self.meeting(with: ["Nora Lindqvist", "Tom Okafor"]).invited == nil)
        #expect(Self.meeting(with: ["Nora Lindqvist"], linked: false).invited == nil)
        #expect(Self.meeting(with: []).invited == nil)
    }

    @Test func countsAreWords() {
        #expect(
            [0, 1, 6].map(NextCall.count) == [
                "No meetings, next 7 days", "1 meeting, next 7 days", "6 meetings, next 7 days",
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
