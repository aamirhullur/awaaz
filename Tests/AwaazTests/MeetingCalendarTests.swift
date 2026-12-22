import AwaazCore
import AwaazMeetings
import AwaazTestSupport
import Foundation
import GRDB
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0017 D26
// ADR 0013 D354
@MainActor @Suite struct MeetingCalendarTests {
    nonisolated static let title = "Kestrel weekly sync"
    nonisolated static let invited = [
        CalendarEvent.Attendee(
            name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true),
        CalendarEvent.Attendee(name: nil, email: "jonah.abernathy@kestrel.example"),
        CalendarEvent.Attendee(name: "Ines Okafor", email: "ines@orbitlabs.example"),
    ]

    nonisolated static func around(_ start: Date) -> [CalendarEvent] {
        [
            CalendarEvent(
                title: "Offsite", start: start.addingTimeInterval(-3600),
                end: start.addingTimeInterval(36_000), origin: .own, isAllDay: true,
                attendees: invited),
            CalendarEvent(
                title: title, start: start.addingTimeInterval(-120),
                end: start.addingTimeInterval(1680), origin: .own, attendees: invited),
            CalendarEvent(
                title: "Later review", start: start.addingTimeInterval(1800),
                end: start.addingTimeInterval(3600), origin: .own, attendees: invited),
        ]
    }

    nonisolated static func before(_ start: Date) -> [CalendarEvent] {
        [
            CalendarEvent(
                title: "Over already", start: start.addingTimeInterval(-3600), end: start,
                origin: .own,
                attendees: invited),
            CalendarEvent(
                title: "Offsite", start: start.addingTimeInterval(-3600),
                end: start.addingTimeInterval(36_000), origin: .own, isAllDay: true,
                attendees: invited),
        ]
    }

    nonisolated static func onWork(_ start: Date) -> [CalendarEvent] {
        [
            CalendarEvent(
                title: title, start: start.addingTimeInterval(-120),
                end: start.addingTimeInterval(1680), origin: .own, attendees: invited,
                calendarID: "work")
        ]
    }

    nonisolated static func onWorkAndTeam(_ start: Date) -> [CalendarEvent] {
        onWork(start) + [
            CalendarEvent(
                title: "Design review", start: start.addingTimeInterval(-120),
                end: start.addingTimeInterval(1680), origin: .own, attendees: invited,
                calendarID: "team")
        ]
    }

    nonisolated static func oneOnOne(_ start: Date) -> [CalendarEvent] {
        [
            CalendarEvent(
                title: title, start: start.addingTimeInterval(-60),
                end: start.addingTimeInterval(1740), origin: .own,
                url: MeetingLiveNamesTests.link, attendees: [invited[0], invited[2]],
                calendarID: "work")
        ]
    }

    static func talk(_ call: FakeCall) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(3)
        call.you.pause(3)
        call.you.say(1.5, loudness: 0.2)
        call.you.pause(1)
    }

    @Test func aMatchingEventNamesTheMeetingAndGivesItItsPeople() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.around)
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            Self.talk(call)
            try await call.start()
            #expect(await eventually { call.meetings.eventContext != nil })
            let context = try #require(call.meetings.eventContext)
            #expect(context.title == Self.title)
            #expect(context.people == ["Mira Castellanos", "Jonah Abernathy", "Ines Okafor"])
            #expect(context.companies == ["Kestrel"])
            // ADR 0011 D423
            #expect(await eventually { call.meetings.eventTitle == Self.title })
            let read = try #require(calendar.reads.first)
            let started = try #require(call.meetings.recording?.startedAt)
            #expect(read.lowerBound == started)
            #expect(read.upperBound.timeIntervalSince(started) >= EventMatch.lead)
            call.play(through: 6.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == Self.title)
            #expect(call.meetings.eventContext == nil, "the names go with the meeting")
            #expect(call.meetings.eventTitle == nil, "the title goes with the meeting")
            #expect(call.heard == ["welcome to awaz", "yes I hear you"])
            #expect(calendar.asked == 0)
            #expect(calendar.checked == 1, "one status read per meeting start")
        }
    }

    // ADR 0017 D60
    @Test(
        arguments: [([], true), (["home"], true), (["work"], false), (["work", "home"], false)]
            as [(Set<String>, Bool)])
    func aCalendarThatIsOffNamesNoMeeting(off: Set<String>, names: Bool) async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.onWork)
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            call.meetings.settings.calendarsOff = off
            try await call.start()
            try #require(await eventually { calendar.answered == 1 })
            #expect(calendar.offs == [off])
            if names { #expect(await eventually { call.meetings.eventContext != nil }) }
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == (names ? Self.title : nil))
        }
    }

    // ADR 0017 D60
    @Test func aCalendarTurnedOffWhileItIsReadNamesNoMeeting() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.onWork)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            await calendar.untilWaiting()
            call.meetings.settings.calendarsOff = ["work"]
            calendar.release()
            await call.meetings.stop()
            #expect(calendar.offs == [[], ["work"]])
            #expect(call.transcript?.meeting.title == nil)
        }
    }

    // ADR 0017 D60
    @Test func aCalendarTurnedOffWhileEndWaitsForItNamesNoMeeting() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.onWork)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            await calendar.untilWaiting()
            let meetings = call.meetings
            let clock = call.rig.clock
            let bound = clock.now.advanced(by: .seconds(3))
            let ending = Task { await meetings.stop() }
            await clock.untilSleeping(until: bound)
            meetings.settings.calendarsOff = ["work"]
            calendar.release()
            await ending.value
            #expect(calendar.offs == [[]], "no match starts once End is pressed")
            #expect(call.transcript?.meeting.title == nil)
        }
    }

    // ADR 0017 D60
    @Test(arguments: [false, true])
    func turningOffOneOfTwoOverlappingCalendarsNamesTheCallBeingRecorded(
        isPaused: Bool
    ) async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.onWorkAndTeam)
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            let started = try #require(call.meetings.recording?.startedAt)
            try #require(await eventually { calendar.answered == 1 })
            #expect(call.meetings.eventContext == nil, "either meeting can be the call")
            if isPaused { call.meetings.pause() }
            call.meetings.settings.calendarsOff = ["team"]
            #expect(await eventually { call.meetings.eventContext?.title == Self.title })
            #expect(calendar.offs == [[], ["team"]])
            #expect(calendar.reads.map(\.lowerBound) == [started, started])
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == Self.title)
        }
    }

    // ADR 0017 D60
    @Test func aCalendarTurnedOnDuringACallNamesTheCallAndTheLinesAlreadyHeard() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.oneOnOne)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(hearing: Self.misheard), calendar: calendar,
            callApps: [MeetingLiveNamesTests.zoom]
        ) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            call.meetings.settings.calendarsOff = ["work"]
            try await call.start(app: MeetingLiveNamesTests.zoom)
            try #require(await eventually { calendar.answered == 1 })
            call.play(through: 5.5)
            try #require(await eventually { call.meetings.excerpt.rows.map(\.name) == [nil] })
            call.meetings.settings.calendarsOff = []
            #expect(
                await eventually { call.meetings.excerpt.rows.map(\.name) == ["Ines Okafor"] })
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.meeting.title == Self.title)
            #expect(transcript.speakers.map(\.name) == ["Ines Okafor"])
        }
    }

    // ADR 0017 D60
    @Test(
        arguments: [(["team"], [[]], false), (["work"], [[], ["team"]], true)]
            as [(Set<String>, [Set<String>], Bool)])
    func switchesFlippedWhileTheCalendarIsReadEndAsTheLastOneSays(
        off: Set<String>, flips: [Set<String>], names: Bool
    ) async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.onWorkAndTeam)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            call.meetings.settings.calendarsOff = off
            try await call.start()
            await calendar.untilWaiting()
            for flip in flips { call.meetings.settings.calendarsOff = flip }
            calendar.release()
            try #require(await eventually { calendar.answered == 2 })
            let read: [Set<String>] = [off] + flips.suffix(1)
            #expect(calendar.offs == read, "only the last switch is read for")
            let title = names ? Self.title : nil
            #expect(
                await eventually { call.meetings.eventContext?.title == title },
                "the read from before the switches names nothing")
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == title)
        }
    }

    // ADR 0017 D60
    @Test(arguments: [false, true])
    func aCalendarTurnedOffDuringACallGivesItNothingMoreUntilItIsOnAgain(
        isOnAgain: Bool
    ) async throws {
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(hearing: Self.misheard),
            calendar: FakeCalendar(access: .granted, events: Self.oneOnOne),
            callApps: [MeetingLiveNamesTests.zoom]
        ) { call in
            for _ in 0..<2 {
                call.them.pause(0.5)
                call.them.say(2, loudness: 0.3)
                call.them.pause(3)
            }
            call.you.pause(11)
            try await call.start(app: MeetingLiveNamesTests.zoom)
            try #require(await eventually { call.meetings.eventContext != nil })
            call.play(through: 5.5)
            try #require(
                await eventually { call.meetings.excerpt.rows.map(\.name) == ["Ines Okafor"] })
            call.meetings.settings.calendarsOff = ["work"]
            #expect(call.meetings.eventContext == nil)
            #expect(call.meetings.excerpt.rows.map(\.name) == [nil], "the panel drops the name")
            if isOnAgain { call.meetings.settings.calendarsOff = [] }
            call.play(through: 11)
            try #require(await eventually { call.meetings.excerpt.rows.count == 2 })
            let name = isOnAgain ? "Ines Okafor" : nil
            #expect(call.meetings.excerpt.rows.map(\.name) == [name, name])
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.speakers.map(\.name) == (isOnAgain ? [name] : []))
            let fixed = "Okafor has the Kestrel numbers"
            let texts = transcript.lines.map(\.text)
            #expect(texts.first?.contains(fixed) == true, "a line already corrected stays")
            #expect(texts.last?.contains(fixed) == isOnAgain)
            #expect(transcript.meeting.title == Self.title)
        }
    }

    @Test func aTitleThePersonTypedIsNeverReplaced() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.around)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            let id = try #require(call.meeting)
            try #require(await eventually { calendar.waiting == 1 })
            try await call.rig.store.queue.write { db in
                try db.execute(
                    sql: "UPDATE meetings SET title = ? WHERE id = ?",
                    arguments: ["Pricing, my notes", id.uuidString])
            }
            calendar.release()
            #expect(await eventually { call.meetings.eventContext != nil })
            for _ in 0..<20 { try await call.rig.store.queue.write { _ in } }
            #expect(call.meetings.eventTitle == nil, "the call was not named for the event")
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == "Pricing, my notes")
            #expect(call.meetings.phase == .idle)
        }
    }

    @Test(arguments: [
        ("denied", CalendarAccess.denied, false),
        ("undecided", CalendarAccess.undecided, false),
        ("granted, nothing at that time", CalendarAccess.granted, true),
    ])
    func withoutAccessOrAnEventTheMeetingIsSavedAsToday(
        _ name: String, access: CalendarAccess, reads: Bool
    ) async throws {
        var baseline: [String] = []
        try await MeetingCoordinatorTests().withCall { call in
            Self.talk(call)
            try await call.start()
            call.play(through: 6.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            baseline = call.lines.map(\.text)
        }
        let calendar = FakeCalendar(access: access, events: Self.before)
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            Self.talk(call)
            try await call.start()
            call.play(through: 6.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            let meeting = try #require(call.transcript?.meeting)
            #expect(meeting.title == nil)
            #expect(meeting.appName == "Call")
            #expect(MeetingListRow.title(of: meeting) == "Call call")
            #expect(meeting.state == .ready)
            #expect(call.lines.map(\.text) == baseline)
            #expect(call.meetings.eventContext == nil)
            #expect(calendar.reads.isEmpty == !reads)
            #expect(calendar.asked == 0, "a meeting never asks on its own")
        }
    }

    // ADR 0017 D30
    @Test func allowingTheCalendarMidCallNamesTheCall() async throws {
        let calendar = FakeCalendar(access: .undecided, events: Self.around)
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            #expect(await call.meetings.calendarAccess() == .undecided)
            #expect(await call.meetings.askForCalendar() == .granted)
            #expect(await eventually { call.meetings.eventContext?.title == Self.title })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == Self.title)
            #expect(calendar.asked == 1)
        }
    }

    nonisolated static let misheard = "so okafer has the kestral numbers"

    nonisolated static func meeting(
        _ title: String, with attendees: [CalendarEvent.Attendee]
    ) -> @Sendable (Date) -> [CalendarEvent] {
        { start in
            [
                CalendarEvent(
                    title: title, start: start.addingTimeInterval(-60),
                    end: start.addingTimeInterval(1740), origin: .own, attendees: attendees)
            ]
        }
    }

    static func recognizer(hearing text: String) -> FakeRecognizer {
        FakeRecognizer(
            takes: ["hello there"],
            hears: { samples in
                Int(((samples.map(abs).max() ?? 0) * 100).rounded()) == 30 ? text : ""
            })
    }

    func line(
        heard text: String = misheard, with calendar: any MeetingCalendar,
        once ready: (MeetingCoordinator) -> Bool
    ) async throws -> MeetingLineRecord? {
        var line: MeetingLineRecord?
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(hearing: text), calendar: calendar
        ) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            #expect(await eventually { ready(call.meetings) })
            call.play(through: 5.5)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            line = call.lines.first
        }
        return line
    }

    // ADR 0017 D28
    @Test func anInviteesNameAndCompanyFixTheWordsHeardForThem() async throws {
        let invited = try #require(
            try await line(
                with: FakeCalendar(access: .granted, events: Self.around),
                once: { $0.eventContext != nil }))
        #expect(invited.heard == Self.misheard)
        #expect(invited.text.contains("Okafor has the Kestrel numbers"))
        let elsewhere = FakeCalendar(access: .granted, events: Self.before)
        let unmatched = try #require(
            try await line(with: elsewhere, once: { _ in !elsewhere.reads.isEmpty }))
        #expect(unmatched.text.contains("okafer has the kestral numbers"))
        let uninvited = try #require(try await line(with: NoCalendar(), once: { _ in true }))
        #expect(uninvited.text.contains("okafer has the kestral numbers"))
    }

    // ADR 0017 D28
    @Test func aCompanyOnlyAnInviteesAddressNamesChangesNoWord() async throws {
        let invited = [
            CalendarEvent.Attendee(
                name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true),
            CalendarEvent.Attendee(name: "Pat Example", email: "pat.example@orvanai.example"),
        ]
        let calendar = FakeCalendar(
            access: .granted, events: Self.meeting("Weekly sync", with: invited))
        let line = try #require(
            try await line(
                heard: "we use OrvanAI for the drafts", with: calendar,
                once: { $0.eventContext != nil }))
        #expect(line.text.contains("use OrvanAI for the drafts"))
    }

    // ADR 0017 D28
    @Test func anInviteeNamedLikeACommonWordNeverReplacesIt() async throws {
        let invited = [
            CalendarEvent.Attendee(
                name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true),
            CalendarEvent.Attendee(name: "Claude", email: "claude@kestrel.example"),
        ]
        let calendar = FakeCalendar(
            access: .granted, events: Self.meeting("Weekly sync", with: invited))
        let line = try #require(
            try await line(
                heard: "we moved it to the cloud last week", with: calendar,
                once: { $0.eventContext != nil }))
        #expect(line.text.contains("moved it to the cloud last week"))
    }

    // ADR 0017 D28
    @Test func shortInviteeNamesNeverReplaceCommonWords() async throws {
        let invited = [
            CalendarEvent.Attendee(
                name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true),
            CalendarEvent.Attendee(name: "Bo Li", email: "bo.li@kestrel.example"),
            CalendarEvent.Attendee(name: "Ty Ng", email: "ty.ng@kestrel.example"),
        ]
        let calendar = FakeCalendar(
            access: .granted, events: Self.meeting("Weekly sync", with: invited))
        let heard = "so we can be there by two to try it and then lie low"
        let line = try #require(
            try await line(heard: heard, with: calendar, once: { $0.eventContext != nil }))
        #expect(line.text.lowercased().contains(heard.dropFirst(3)))
    }

    // ADR 0017 D26
    // ADR 0013 D435
    @Test func endWaitsAtMostThreeSecondsForTheCalendar() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.around)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            await calendar.untilWaiting()
            let meetings = call.meetings
            let clock = call.rig.clock
            let bound = clock.now.advanced(by: .seconds(3))
            let ending = Task { await meetings.stop() }
            await clock.untilSleeping(until: bound)
            #expect(!call.callTrack.isRunning && !call.youTrack.isRunning)
            await clock.advance(by: .milliseconds(2900))
            #expect(
                clock.deadlines.contains(bound),
                "End waits for the calendar until 3 s after its press")
            #expect(calendar.waiting == 1)
            #expect(meetings.phase != .idle, "End waits for the calendar up to its bound")
            await clock.advance(by: .milliseconds(100))
            await ending.value
            #expect(
                meetings.phase == .idle, "End stops waiting for the calendar 3 s after its press")
            #expect(calendar.waiting == 1, "End ends without the calendar's answer")
            calendar.release()
            await calendar.untilAnswered()
            for _ in 0..<20 { try await call.rig.store.queue.write { _ in } }
            #expect(call.transcript?.meeting.title == nil, "a late answer names nothing")
            #expect(meetings.eventContext == nil)
        }
    }

    // ADR 0017 D26
    // ADR 0013 D435
    @Test func cancellingEndStopsItsWaitForTheCalendar() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.around)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            await calendar.untilWaiting()
            let meetings = call.meetings
            let clock = call.rig.clock
            let bound = clock.now.advanced(by: .seconds(3))
            let ending = Task { await meetings.stop() }
            await clock.untilSleeping(until: bound)
            ending.cancel()
            await ending.value
            #expect(meetings.phase == .idle, "a cancelled End stops waiting at once")
            #expect(clock.now < bound, "with the clock still before its bound")
            #expect(!clock.deadlines.contains(bound), "its timeout is cancelled")
            #expect(calendar.cancelled == 1, "its lookup is cancelled")
            calendar.release()
            await calendar.untilAnswered()
            for _ in 0..<20 { try await call.rig.store.queue.write { _ in } }
            #expect(call.transcript?.meeting.title == nil, "a late answer names nothing")
        }
    }

    @Test func aRefusalChangesNothing() async throws {
        let calendar = FakeCalendar(access: .undecided, answer: .denied, events: Self.around)
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            try await call.start()
            #expect(await call.meetings.askForCalendar() == .denied)
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == nil)
            #expect(calendar.reads.isEmpty)
        }
    }
}
