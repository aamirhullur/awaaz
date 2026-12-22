import AwaazMeetings
import AwaazTestSupport
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0017 D63
@MainActor @Suite struct CalendarModelTests {
    nonisolated static let now = Date(timeIntervalSinceReferenceDate: 812_000_000)
    nonisolated static let work = CalendarAccount(
        id: "google", name: "Fernwood", kind: .other,
        calendars: [
            CalendarAccount.Listed(id: "team", name: "Team", color: .green),
            CalendarAccount.Listed(id: "work", name: "Work", color: .blue),
        ])
    nonisolated static let home = CalendarAccount(
        id: "icloud", name: "iCloud", kind: .iCloud,
        calendars: [CalendarAccount.Listed(id: "home", name: "Home", color: .red)])

    nonisolated static func event(
        _ title: String, inMinutes minutes: Double, lasting length: Double = 30,
        on calendarID: String, id: String? = nil,
        answer: CalendarEvent.Attendee.Response = .accepted
    ) -> CalendarEvent {
        CalendarEvent(
            title: title, start: now.addingTimeInterval(minutes * 60),
            end: now.addingTimeInterval((minutes + length) * 60), origin: .own,
            attendees: [
                CalendarEvent.Attendee(
                    name: "Nora Lindqvist", email: nil, isYou: true, response: answer),
                CalendarEvent.Attendee(name: "Tom Okafor", email: nil),
            ], externalID: id, calendarID: calendarID)
    }

    static func model(
        _ events: [CalendarEvent], open: @escaping (URL) -> Void = { _ in }
    ) -> (calendar: FakeCalendar, model: CalendarModel) {
        let calendar = FakeCalendar(
            access: .granted, accounts: [work, home], events: { _ in events })
        return (calendar, CalendarModel(calendar: calendar, open: open))
    }

    static func title(_ next: NextCall) -> String? {
        guard case .meeting(let meeting) = next else { return nil }
        return meeting.title
    }

    // ADR 0017 D61
    @Test func theNextMeetingAndTheCountsLeaveOutACalendarThatIsOff() async throws {
        let (calendar, model) = Self.model([
            Self.event("Roadmap review", inMinutes: 25, on: "work"),
            Self.event("Design sync", inMinutes: 90, on: "team"),
            Self.event("Kestrel standup", inMinutes: 1440, on: "work"),
        ])
        #expect(model.week(at: Self.now, off: []) == nil, "nothing is known before a read")
        await model.read()
        #expect(calendar.offs == [[]], "the counts take every calendar's events")
        let week = try #require(model.week(at: Self.now, off: []))
        #expect(Self.title(week.next) == "Roadmap review")
        #expect(week.counts == ["work": 2, "team": 1, "home": 0])
        let without = try #require(model.week(at: Self.now, off: ["work"]))
        #expect(Self.title(without.next) == "Design sync")
        #expect(
            without.counts == ["work": 2, "team": 1, "home": 0], "an off calendar still counts")
        #expect(
            model.week(at: Self.now, off: ["work", "team", "home"])?.next == .everyCalendarOff)
        let later = try #require(
            model.week(at: Self.now.addingTimeInterval(3600), off: []))
        #expect(Self.title(later.next) == "Design sync", "a passed meeting gives way to the next")
    }

    // ADR 0017 D61
    @Test func noCallsIsSaidOfTheCalendarsThatAreOnWhenOneThatIsOffHasThem() async throws {
        let (_, model) = Self.model([Self.event("Design sync", inMinutes: 90, on: "team")])
        await model.read()
        #expect(model.week(at: Self.now, off: ["team"])?.next == .onlyInCalendarsOff)
        let (_, empty) = Self.model([])
        await empty.read()
        #expect(empty.week(at: Self.now, off: ["team"])?.next == .nothingAhead)
    }

    // ADR 0017 D61
    @Test func meetingsAtOneTimeCountAndAreSaidToOverlapUntilOneCalendarIsOff() async throws {
        let (_, model) = Self.model([
            Self.event("Roadmap review", inMinutes: 25, on: "work"),
            Self.event("Design sync", inMinutes: 25, on: "team"),
        ])
        await model.read()
        let both = try #require(model.week(at: Self.now, off: []))
        #expect(both.next == .overlapping(acrossCalendars: true))
        #expect(both.counts == ["work": 1, "team": 1, "home": 0])
        let one = try #require(model.week(at: Self.now, off: ["team"]))
        #expect(Self.title(one.next) == "Roadmap review")
        #expect(one.counts == both.counts)
    }

    // ADR 0017 D61
    @Test(arguments: [("team", true), ("work", false)])
    func aDoubleBookedHourIsNotSkippedForALaterMeeting(
        second: String, acrossCalendars: Bool
    ) async throws {
        let (_, model) = Self.model([
            Self.event("Kestrel standup", inMinutes: 2880, on: "home"),
            Self.event("Roadmap review", inMinutes: 25, on: "work"),
            Self.event("Design sync", inMinutes: 25, on: second),
        ])
        await model.read()
        let week = try #require(model.week(at: Self.now, off: []))
        #expect(week.next == .overlapping(acrossCalendars: acrossCalendars))
    }

    // ADR 0017 D61
    @Test func aMeetingTheCallWouldNotTakeGivesWayWithoutAWordOfOverlap() async throws {
        let (_, backToBack) = Self.model([
            Self.event("Kestrel standup", inMinutes: -8, lasting: 15, on: "work"),
            Self.event("Roadmap review", inMinutes: 7, on: "work"),
        ])
        await backToBack.read()
        let soon = try #require(backToBack.week(at: Self.now, off: []))
        #expect(Self.title(soon.next) == "Roadmap review", "the standup ends as it starts")
        let (_, unanswered) = Self.model([
            Self.event("Kestrel all hands", inMinutes: 25, on: "work", answer: .unanswered),
            Self.event("Roadmap review", inMinutes: 30, on: "work"),
        ])
        await unanswered.read()
        let accepted = try #require(unanswered.week(at: Self.now, off: []))
        #expect(Self.title(accepted.next) == "Roadmap review", "a call at either start is this one")
    }

    // ADR 0017 D61
    @Test func oneInviteOnTwoCalendarsCountsOnEachAndOverlapsNothing() async throws {
        let work = Self.event("Roadmap review", inMinutes: 25, on: "work", id: "review")
        let (_, accepted) = Self.model([
            work, Self.event("Roadmap review", inMinutes: 25, on: "team", id: "review"),
        ])
        await accepted.read()
        let week = try #require(accepted.week(at: Self.now, off: []))
        #expect(Self.title(week.next) == "Roadmap review")
        #expect(week.counts == ["work": 1, "team": 1, "home": 0])
        let (_, declined) = Self.model([
            work,
            Self.event(
                "Roadmap review", inMinutes: 25, on: "team", id: "review", answer: .declined),
        ])
        await declined.read()
        #expect(declined.week(at: Self.now, off: [])?.next == .nothingAhead)
    }

    // ADR 0017 D63
    @Test func theCalendarIsReadAgainBeforeTheWeekShownRunsPastWhatWasRead() async throws {
        let (calendar, model) = Self.model([])
        let following = Task { await model.follow() }
        try #require(await eventually { model.hasRead })
        let read = try #require(calendar.reads.first)
        #expect(
            read.upperBound.timeIntervalSince(read.lowerBound) >= CalendarModel.ahead + 24 * 3600)
        let answered = calendar.answered
        model.keepUp(with: read.lowerBound.addingTimeInterval(23 * 3600))
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.answered == answered, "the week still lies in what was read")
        model.keepUp(with: read.lowerBound.addingTimeInterval(24 * 3600))
        #expect(await eventually { calendar.answered == answered + 1 })
        following.cancel()
        await following.value
    }

    // ADR 0017 D63
    @Test func theCalendarIsReadAgainOnAChangeAndWhenAskedAndNotOnceLeft() async throws {
        let (calendar, model) = Self.model([Self.event("Design sync", inMinutes: 90, on: "team")])
        model.readAgain()
        let following = Task { await model.follow() }
        try #require(await eventually { calendar.answered == 1 })
        try #require(await eventually { model.accounts == [Self.work, Self.home] })
        calendar.sync([Self.home])
        try #require(await eventually { model.accounts == [Self.home] })
        let read = calendar.answered
        model.readAgain()
        #expect(await eventually { calendar.answered == read + 1 })
        following.cancel()
        await following.value
        #expect(model.hasRead, "the tab opens again with its card drawn")
        model.readAgain()
        calendar.sync([Self.work])
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.answered == read + 1)
    }

    // ADR 0017 D63
    @Test func whatIsAskedDuringAReadEndsInOneMoreAndNeverOneBesideIt() async {
        let (calendar, model) = Self.model([])
        calendar.hold()
        let following = Task { await model.follow() }
        await calendar.untilWaiting()
        for _ in 0..<3 { model.readAgain() }
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.reads.count == 1)
        calendar.release()
        await calendar.untilAnswered(2)
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.reads.count == 2)
        following.cancel()
        await following.value
    }

    // ADR 0017 D63
    @Test func aReadThatEndsAfterTheTabIsLeftIsDropped() async {
        let (calendar, model) = Self.model([Self.event("Design sync", inMinutes: 90, on: "team")])
        calendar.hold()
        let following = Task { await model.follow() }
        await calendar.untilWaiting()
        following.cancel()
        calendar.release()
        await following.value
        #expect(calendar.answered == 1)
        #expect(!model.hasRead && model.accounts.isEmpty)
    }

    // ADR 0017 D63
    @Test func accessTakenAwayAndGivenBackIsNoNewAccount() async throws {
        let (calendar, model) = Self.model([Self.event("Design sync", inMinutes: 90, on: "team")])
        let following = Task { await model.follow() }
        try #require(await eventually { model.hasRead })
        calendar.allow(.denied)
        try #require(await eventually { !model.hasRead })
        #expect(model.accounts.isEmpty)
        calendar.allow(.granted)
        try #require(await eventually { model.hasRead })
        #expect(model.accounts == [Self.work, Self.home])
        #expect(model.arrived.isEmpty)
        following.cancel()
        await following.value
    }

    // ADR 0017 D63
    // ADR 0013 D434
    @Test func theAppForgetsTheCalendarOnceItMayNotReadIt() async {
        let calendar = FakeCalendar(access: .granted, accounts: [Self.home])
        var parts = MeetingCoordinator.Parts()
        parts.calendar = calendar
        let leftovers: Leftovers
        do {
            let app = AppState(
                offscreen: nil, defaults: TestDefaults(),
                storeDirectory: URL(filePath: NSTemporaryDirectory()), meetingParts: parts)
            leftovers = Leftovers(app, app.coordinator)
            await app.calendars.read()
            await app.refreshCalendarAccess()
            #expect(app.calendars.accounts == [Self.home])
            calendar.allow(.denied)
            await app.refreshCalendarAccess()
            #expect(!app.calendars.hasRead && app.calendars.accounts.isEmpty)
        }
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    // ADR 0017 D64
    // ADR 0017 D65
    @Test func theWaitForAnAccountEndsWhenOneAppears() async throws {
        var opened: [URL] = []
        let calendar = FakeCalendar(access: .granted, accounts: [Self.home])
        let model = CalendarModel(calendar: calendar) { opened.append($0) }
        let following = Task { await model.follow() }
        try #require(await eventually { model.accounts == [Self.home] })
        model.addAccount()
        #expect(model.adding == .steps && !model.isWaiting)
        model.openAccounts()
        #expect(model.isWaiting)
        #expect(
            opened.map(\.absoluteString) == [
                "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"
            ])
        let grown = CalendarAccount(
            id: "icloud", name: "iCloud", kind: .iCloud,
            calendars: Self.home.calendars + [Self.work.calendars[0]])
        calendar.sync([grown])
        try #require(await eventually { model.accounts == [grown] })
        #expect(model.isWaiting, "a calendar more in an account it knows is no new account")
        model.openAccounts()
        #expect(model.isWaiting && opened.count == 2)
        calendar.sync([Self.work, grown])
        #expect(await eventually { model.adding == nil })
        #expect(model.arrived == ["google"])
        following.cancel()
        await following.value
        #expect(model.arrived.isEmpty)
    }

    // ADR 0017 D64
    @Test(arguments: [true, false])
    func anAccountAddedWithoutTheCardsButtonIsNoticedToo(stepsShow: Bool) async throws {
        let calendar = FakeCalendar(access: .granted, accounts: [Self.home])
        let model = CalendarModel(calendar: calendar) { _ in }
        let following = Task { await model.follow() }
        try #require(await eventually { model.accounts == [Self.home] })
        #expect(model.arrived.isEmpty, "the first read finds nothing new")
        if stepsShow { model.addAccount() }
        calendar.sync([Self.work, Self.home])
        #expect(await eventually { model.arrived == ["google"] })
        #expect(model.adding == nil)
        following.cancel()
        await following.value
    }

    // ADR 0017 D64
    @Test func anAccountThatGoesAndComesBackArrivesAgain() async {
        let calendar = FakeCalendar(access: .granted, accounts: [Self.home])
        let model = CalendarModel(calendar: calendar) { _ in }
        await model.read()
        for _ in 0..<2 {
            calendar.sync([Self.work, Self.home])
            await model.read()
            #expect(model.arrived == ["google"])
            calendar.sync([Self.home])
            await model.read()
            #expect(model.arrived.isEmpty, "an account that is gone has not arrived")
        }
    }

    // ADR 0017 D64
    @Test func leavingOrCancelEndsTheWait() async throws {
        let (_, model) = Self.model([])
        let following = Task { await model.follow() }
        try #require(await eventually { !model.accounts.isEmpty })
        model.addAccount()
        model.openAccounts()
        model.stopAdding()
        #expect(model.adding == nil)
        model.addAccount()
        model.openAccounts()
        following.cancel()
        await following.value
        #expect(model.adding == nil)
    }

    // ADR 0017 D65
    @Test func aRefusalIsUndoneInTheCalendarsPartOfPrivacySettings() {
        var opened: [URL] = []
        let (_, model) = Self.model([], open: { opened.append($0) })
        model.openPrivacy()
        #expect(
            opened.map(\.absoluteString) == [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
            ])
    }
}
