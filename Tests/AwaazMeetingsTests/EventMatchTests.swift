import AwaazCore
import Foundation
import Testing

@testable import AwaazMeetings

// ADR 0017 D26
@Suite struct EventMatchTests {
    typealias Origin = CalendarEvent.Origin

    static let start = Date(timeIntervalSinceReferenceDate: 812_000_000)
    static let browser = "com.google.Chrome"
    static let zoomApp = "us.zoom.xos"
    static let slack = "com.tinyspeck.slackmacgap"
    static let meetLink = "Join with Google Meet: https://meet.google.com/abc-defg-hij"
    static let zoomLink = "https://us02web.zoom.us/j/81234567890"

    static func others(_ count: Int) -> [CalendarEvent.Attendee] {
        (0..<count).map { CalendarEvent.Attendee(name: "Person \($0)", email: nil) }
    }

    static func you(
        _ response: CalendarEvent.Attendee.Response = .accepted
    )
        -> CalendarEvent.Attendee
    {
        CalendarEvent.Attendee(
            name: "Mira Castellanos", email: nil, isYou: true, response: response)
    }

    static func people(_ count: Int) -> [CalendarEvent.Attendee] {
        [you()] + others(count - 1)
    }

    static func event(
        _ title: String, from minutes: Double, to end: Double, people count: Int = 2,
        origin: Origin = .own, location: String? = nil, notes: String? = nil,
        isAllDay: Bool = false, isCanceled: Bool = false, isFree: Bool = false,
        attendees: [CalendarEvent.Attendee]? = nil, id: String? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            title: title, start: start.addingTimeInterval(minutes * 60),
            end: start.addingTimeInterval(end * 60), origin: origin, isAllDay: isAllDay,
            isCanceled: isCanceled, isFree: isFree, location: location, notes: notes,
            attendees: attendees ?? people(count), externalID: id)
    }

    static func match(_ events: [CalendarEvent], in app: String = browser) -> String? {
        EventMatch.event(
            recordingAt: start, in: app, isBrowser: Browsers.contains(app), among: events)?.title
    }

    // ADR 0017 D50
    @Test func aMeetingOfEveryAppCanBeAnEventOfAnyService() {
        let facetime = Self.event(
            "Weekly sync", from: 0, to: 30, notes: "https://facetime.apple.com/join#v=1&p=example")
        #expect(
            EventMatch.event(recordingAt: Self.start, in: nil, isBrowser: false, among: [facetime])?
                .title == "Weekly sync")
        #expect(
            EventMatch.event(
                recordingAt: Self.start, in: Self.slack, isBrowser: false, among: [facetime])
                == nil,
            "an app that is not FaceTime still cannot be a FaceTime call")
    }

    @Test func anEventInProgressAtTheStartIsTheMeeting() {
        #expect(Self.match([Self.event("Kestrel standup", from: -5, to: 25)]) == "Kestrel standup")
        #expect(Self.match([Self.event("Begins now", from: 0, to: 30)]) == "Begins now")
    }

    @Test(arguments: [(9.0, true), (10.0, true), (10.1, false), (45.0, false)])
    func anEventStartingSoonAfterIsTheMeetingUpToTenMinutes(minutes: Double, matches: Bool) {
        let soon = Self.event("Soon", from: minutes, to: minutes + 30)
        #expect((Self.match([soon]) != nil) == matches)
    }

    @Test(arguments: [(-15.0, true), (-15.1, false), (-40.0, false)])
    func anEventThatBeganUpToFifteenMinutesBeforeIsTheMeeting(minutes: Double, matches: Bool) {
        let begun = Self.event("Begun", from: minutes, to: minutes + 60)
        #expect((Self.match([begun]) != nil) == matches)
    }

    @Test func aCallJoinedMoreThanFifteenMinutesLateHasNoEvent() {
        #expect(Self.match([Self.event("Kestrel all hands", from: -20, to: 40, people: 9)]) == nil)
    }

    @Test func aMeetingStartingBeatsTheOneEndingWithMorePeople() {
        let events = [
            Self.event("Eng sync", from: -28, to: 2, people: 8),
            Self.event("Tamsin / Ravi 1:1", from: 2, to: 32, people: 3),
        ]
        #expect(Self.match(events) == "Tamsin / Ravi 1:1")
    }

    @Test func aLateRecordingInsideARunningMeetingNeverTakesTheNext() {
        let doubleBooked = [
            Self.event("Platform sync", from: -22, to: 38, people: 6),
            Self.event("Tamsin / Ravi 1:1", from: 8, to: 38, people: 2),
        ]
        #expect(Self.match(doubleBooked) == nil)
        let backToBack = [
            Self.event("Design review", from: -22, to: 8, people: 5),
            Self.event("Pricing chat", from: 8, to: 38, people: 3),
        ]
        #expect(Self.match(backToBack) == nil)
        let joinedLate = [
            Self.event("Platform sync", from: -7, to: 38, people: 6),
            Self.event("Tamsin / Ravi 1:1", from: 8, to: 38, people: 2),
        ]
        #expect(Self.match(joinedLate) == "Platform sync")
    }

    @Test func aHiddenMeetingStartingNearerThanTheRunningOneNamesNoCall() {
        let atTwelvePast = [
            Self.event("Platform sync", from: -12, to: 33, people: 6),
            Self.event("Tamsin / Ravi 1:1", from: 3, to: 33, people: 2),
        ]
        #expect(Self.match(atTwelvePast) == nil)
    }

    @Test func onlyARunningMeetingOfYoursHidesTheNext() {
        let next = Self.event("Tamsin / Ravi 1:1", from: 5, to: 35)
        let running = [
            Self.event("Lunch", from: -20, to: 40, isFree: true),
            Self.event("Board prep", from: -20, to: 40, attendees: Self.others(12)),
            Self.event("Offsite", from: -300, to: 240, people: 30),
            Self.event("Holiday", from: -600, to: 840, isAllDay: true),
        ]
        #expect(Self.match(running + [next]) == "Tamsin / Ravi 1:1")
    }

    @Test func theNearestStartWins() {
        let running = [
            Self.event("Earlier", from: -12, to: 30, people: 8),
            Self.event("Nearer", from: -3, to: 27, people: 3),
        ]
        #expect(Self.match(running) == "Nearer")
        let coming = [
            Self.event("Nearer", from: 3, to: 30, people: 3),
            Self.event("Later", from: 8, to: 40, people: 8),
        ]
        #expect(Self.match(coming) == "Nearer")
    }

    @Test(arguments: [(1.5, nil), (2.0, nil), (2.5, "Nearer")] as [(Double, String?)])
    func startsWithinTwoMinutesOfEachOtherAreEquallyNear(apart: Double, named: String?) {
        for first in [1, 0, -0.5] {
            let events = [
                Self.event("Nearer", from: first, to: 31, notes: Self.meetLink),
                Self.event("Farther", from: first + apart, to: 31, notes: Self.meetLink),
            ]
            #expect(Self.match(events) == named, "the first starts at \(first)")
            #expect(Self.match(events.reversed()) == named, "the first starts at \(first)")
        }
    }

    @Test func aBlockOfFourHoursOrMoreIsNeverTheCall() {
        #expect(Self.match([Self.event("Offsite", from: -300, to: 240, people: 30)]) == nil)
        let offsite = Self.event("Offsite", from: -2, to: 538, people: 30)
        #expect(Self.match([offsite]) == nil)
        let workshop = Self.event("Workshop", from: -2, to: 238, location: Self.zoomLink)
        #expect(Self.match([workshop], in: Self.zoomApp) == nil)
        #expect(Self.match([offsite, Self.event("Kickoff", from: 3, to: 33)]) == "Kickoff")
        let linked = Self.event("Offsite", from: 0, to: 540, people: 30, location: Self.zoomLink)
        let kickoff = Self.event("Kickoff", from: 0, to: 30)
        #expect(Self.match([linked, kickoff], in: Self.zoomApp) == "Kickoff")
        #expect(Self.match([Self.event("Long review", from: -2, to: 237)]) == "Long review")
    }

    @Test func aBlockWithNoInviteesAndNoCallLinkIsNeverTheCall() {
        let room = CalendarEvent.Attendee(name: "Room 4B", email: nil, kind: .room)
        let shared = CalendarEvent.Attendee(
            name: "Design team",
            email: MeetingEventContextTests.address(on: "group.calendar.google.com"))
        let blocks = [
            Self.event("Focus", from: -13, to: 62, attendees: []),
            Self.event("Lunch", from: -8, to: 52, attendees: []),
            Self.event(
                "Deep work (Planwise)", from: -5, to: 85,
                notes: "Scheduled by Planwise: https://planwise.example/t/4821",
                attendees: [Self.you()]),
            Self.event("Desk time", from: -10, to: 50, attendees: [Self.you(), room]),
            Self.event("On call", from: -10, to: 50, attendees: [Self.you(), shared]),
        ]
        let oneOnOne = Self.event("Tamsin / Mira 1:1", from: 2, to: 32, location: Self.zoomLink)
        for block in blocks {
            #expect(
                Self.match([block, oneOnOne], in: Self.zoomApp) == "Tamsin / Mira 1:1",
                "\(block.title)")
            #expect(Self.match([block], in: Self.zoomApp) == nil, "\(block.title)")
        }
        let cafe = Self.event("Block", from: -2, to: 58, location: "Zoomtown Cafe", attendees: [])
        #expect(Self.match([cafe, oneOnOne], in: Self.zoomApp) == "Tamsin / Mira 1:1")
        #expect(Self.match([cafe], in: Self.zoomApp) == nil)
        let hours = Self.event(
            "Office hours", from: -2, to: 58, location: Self.zoomLink, attendees: [])
        #expect(Self.match([hours], in: Self.zoomApp) == "Office hours")
    }

    @Test func freeTimeAndOtherPeoplesEventsNeverMatch() {
        let events = [
            Self.event("Lunch", from: -5, to: 55, isFree: true),
            Self.event("Board prep", from: -2, to: 58, attendees: Self.others(12)),
        ]
        #expect(Self.match(events) == nil)
        let mine = Self.event("Mine", from: 0, to: 30, notes: Self.meetLink, attendees: [])
        #expect(Self.match(events + [mine]) == "Mine")
    }

    @Test(
        arguments: [
            ("read-only shared", Origin(allowsChanges: false), false),
            ("subscription", Origin(isSubscribed: true), false),
            ("birthdays", Origin(isSubscribed: true, allowsChanges: false), false),
            ("another writable", Origin(), false),
            ("default for new events", Origin.own, true),
            ("on this Mac", Origin(isLocal: true), true),
        ])
    func anEventWithNoInviteesIsYoursOnlyOnYourDefaultCalendarOrThisMac(
        _ calendar: String, origin: Origin, matches: Bool
    ) {
        let interview = Self.event(
            "Interview with Jane Smith", from: 3, to: 48, origin: origin, notes: Self.meetLink,
            attendees: [])
        #expect((Self.match([interview]) != nil) == matches)
    }

    @Test func anEventThatListsYouIsYoursOnAnyCalendarYouCanChange() {
        let invite = { (origin: Origin) in
            Self.event("Kestrel standup", from: 0, to: 15, people: 4, origin: origin)
        }
        #expect(Self.match([invite(Origin())]) == "Kestrel standup")
        #expect(Self.match([invite(Origin(allowsChanges: false))]) == nil)
        #expect(Self.match([invite(Origin(isSubscribed: true))]) == nil)
    }

    @Test func anEventThatHasEndedIsNot() {
        #expect(Self.match([Self.event("Over", from: -30, to: 0)]) == nil)
        #expect(Self.match([]) == nil)
    }

    @Test func allDayDeclinedAndCanceledEventsNeverMatch() {
        let declined =
            Self.others(3) + [
                CalendarEvent.Attendee(name: "Me", email: nil, isYou: true, response: .declined)
            ]
        let events = [
            Self.event("Offsite", from: -600, to: 840, people: 20, isAllDay: true),
            Self.event(
                "Declined review", from: -5, to: 25, notes: Self.meetLink, attendees: declined),
            Self.event("Canceled sync", from: 2, to: 30, people: 9, isCanceled: true),
        ]
        #expect(Self.match(events) == nil)
        #expect(Self.match(events + [Self.event("Kept", from: 0, to: 30, people: 2)]) == "Kept")
    }

    @Test func anEventLinkedToTheCallsServiceBeatsOneWithMorePeople() {
        let events = [
            Self.event("Big review, no link", from: 2, to: 32, people: 12),
            Self.event("Meet call", from: 4, to: 34, people: 3, notes: Self.meetLink),
        ]
        #expect(Self.match(events) == "Meet call")
    }

    @Test func aMeetLinkIsNotAZoomCall() {
        let events = [
            Self.event("Meet standup", from: 1, to: 25, people: 10, notes: Self.meetLink),
            Self.event("Zoom intro", from: 4, to: 30, people: 2, location: Self.zoomLink),
        ]
        #expect(Self.match(events, in: Self.zoomApp) == "Zoom intro")
        #expect(Self.match(events, in: Self.browser) == "Meet standup")
        #expect(Self.match([events[0]], in: Self.zoomApp) == nil)
    }

    @Test func aLinkToAServiceThatCannotRunInTheAppRulesTheEventOut() {
        let events = [
            Self.event("Meet review", from: -5, to: 25, people: 8, notes: Self.meetLink),
            Self.event("Pricing chat", from: -2, to: 28, people: 3),
        ]
        #expect(Self.match(events, in: Self.zoomApp) == "Pricing chat")
        #expect(Self.match(events, in: Self.browser) == "Meet review")
        #expect(Self.match([events[0]], in: Self.zoomApp) == nil)
        let review = Self.event("Design review", from: -2, to: 28, people: 5, notes: Self.meetLink)
        #expect(Self.match([review], in: Self.zoomApp) == nil, "an ad-hoc Zoom call at 14:02")
        #expect(Self.match([review], in: Self.browser) == "Design review")
    }

    @Test func aHuddleInSlackIsNotAZoomOrMeetCall() {
        let events = [
            Self.event("Zoom sync", from: 2, to: 32, location: Self.zoomLink),
            Self.event("Design chat", from: 4, to: 34),
        ]
        #expect(Self.match(events, in: Self.slack) == "Design chat")
        #expect(Self.match(events, in: Self.browser) == "Zoom sync")
        #expect(Self.match([events[0]], in: Self.slack) == nil)
    }

    @Test(arguments: [CalendarEvent.Attendee.Response.unanswered, .tentative])
    func anAcceptedInviteBeatsOneNotYetAccepted(_ answer: CalendarEvent.Attendee.Response) {
        let allHands = Self.event(
            "Kestrel all hands", from: -1, to: 59, location: Self.zoomLink,
            attendees: [Self.you(answer)] + Self.others(40))
        let oneOnOne = Self.event("Tamsin / Mira 1:1", from: 4, to: 34, location: Self.zoomLink)
        #expect(Self.match([allHands, oneOnOne], in: Self.zoomApp) == "Tamsin / Mira 1:1")
        #expect(Self.match([allHands], in: Self.zoomApp) == "Kestrel all hands")
        let invite = Self.event(
            "Roadmap readout", from: 2, to: 32, location: Self.zoomLink,
            attendees: [Self.you(answer)] + Self.others(12))
        let sync = Self.event("Pricing sync", from: 6, to: 36, location: Self.zoomLink)
        #expect(Self.match([invite, sync], in: Self.zoomApp) == "Pricing sync")
        let running = Self.event("Platform sync", from: -5, to: 55, location: Self.zoomLink)
        let laterInvite = Self.event(
            "Roadmap readout", from: 6, to: 36, location: Self.zoomLink,
            attendees: [Self.you(answer)] + Self.others(12))
        #expect(Self.match([running, laterInvite], in: Self.zoomApp) == "Platform sync")
        let unlinked = Self.event("Pricing chat", from: 1, to: 31)
        #expect(Self.match([allHands, unlinked], in: Self.zoomApp) == "Kestrel all hands")
    }

    @Test func oneEventOnTwoCalendarsIsOneEvent() {
        let mine = Self.event(
            "Kestrel standup", from: -2, to: 13, people: 6, notes: Self.meetLink, id: "standup-7")
        let shared = Self.event(
            "Kestrel standup", from: -2, to: 13, people: 6, origin: Origin(), notes: Self.meetLink,
            id: "standup-7")
        #expect(Self.match([mine, shared]) == "Kestrel standup")
        let other = Self.event(
            "Pricing chat", from: -2, to: 13, people: 6, notes: Self.meetLink, id: "pricing-3")
        #expect(Self.match([mine, shared, other]) == nil)
    }

    @Test func aCopyDeclinedOrCanceledOnAnyCalendarRulesTheEventOut() {
        let accepted = Self.event(
            "Kestrel standup", from: -2, to: 13, people: 6, notes: Self.meetLink, id: "standup-7")
        let declined = Self.event(
            "Kestrel standup", from: -2, to: 13, origin: Origin(), notes: Self.meetLink,
            attendees: [Self.you(.declined)] + Self.others(5), id: "standup-7")
        let canceled = Self.event(
            "Kestrel standup", from: -2, to: 13, people: 6, origin: Origin(), notes: Self.meetLink,
            isCanceled: true, id: "standup-7")
        #expect(Self.match([accepted, declined]) == nil)
        #expect(Self.match([declined, accepted]) == nil)
        #expect(Self.match([accepted, canceled]) == nil)
        #expect(Self.match([accepted]) == "Kestrel standup")
    }

    @Test func twoEventsWithTheSameTitleAndTimesAreTwoEvents() {
        let invitees = { (name: String) in
            [Self.you(), CalendarEvent.Attendee(name: name, email: nil)]
        }
        let first = Self.event(
            "Weekly sync", from: -2, to: 28, notes: Self.meetLink,
            attendees: invitees("Tamsin Hale"),
            id: "weekly-a")
        let second = Self.event(
            "Weekly sync", from: -2, to: 28, notes: Self.meetLink,
            attendees: invitees("Ravi Okoro"),
            id: "weekly-b")
        #expect(Self.match([first, second]) == nil)
        let unnamed = [first, second].map {
            CalendarEvent(
                title: $0.title, start: $0.start, end: $0.end, origin: $0.origin,
                notes: Self.meetLink, attendees: $0.attendees)
        }
        #expect(Self.match(unnamed) == nil)
    }

    @Test func twoEventsThatFitEquallyNameNoCall() {
        let rooms = (0..<4).map {
            CalendarEvent.Attendee(name: "Room \($0)", email: nil, kind: .room)
        }
        let together = [
            Self.event(
                "Three and rooms", from: -2, to: 25, notes: Self.meetLink,
                attendees: Self.people(3) + rooms),
            Self.event("Four", from: -2, to: 30, people: 4, notes: Self.meetLink),
        ]
        #expect(Self.match(together) == nil)
        let twoServices = [
            Self.event("Zoom intro", from: 2, to: 32, people: 3, location: Self.zoomLink),
            Self.event("Meet intro", from: 2, to: 32, people: 8, notes: Self.meetLink),
        ]
        #expect(Self.match(twoServices, in: Self.browser) == nil)
        #expect(Self.match(twoServices, in: Self.zoomApp) == "Zoom intro")
    }

    @Test(
        arguments: [
            ("Microsoft Teams Meeting", nil, [CallApps.Service.teams]),
            (nil, "Join: https://meet.google.com/abc-defg-hij?authuser=0", [.meet]),
            ("https://us02web.zoom.us/j/81234567890?pwd=x", nil, [.zoom]),
            (nil, "https://kestrel.webex.com/meet/mira", [.webex]),
            (nil, "Join on teams.microsoft.com/l/meetup-join/19%3a", [.teams]),
            (nil, "Join: https://teams.cloud.microsoft/meet/2345678901234?p=x", [.teams]),
            ("https://example.zoomgov.com/j/1612345678", nil, [.zoom]),
            ("Slack", "Thread: https://app.slack.com/client/T0EXAMPLE/C0EXAMPLE", []),
            ("Room 4B", "we can zoom out on the roadmap", []),
            (nil, "https://notzoom.us/j/1", []),
            ("Zoom", "or dial in", [.zoom]),
            ("Zoom Meeting", nil, [.zoom]),
            ("Microsoft Teams Meeting; Room 4B", nil, [.teams]),
            ("Zoomtown Cafe", nil, []),
            ("Zoom Room 3, 2nd floor", nil, []),
            ("Huddle room (has Zoom)", nil, []),
            ("https://zoom.example.test/j/123", nil, []),
            ("https://example.test/zoomprep", nil, []),
            (nil, "Questions? Write to help@zoom.us", []),
            (nil, "Organizer: mira.castellanos@meet.google.com", []),
            (nil, "Join https://us02web.zoom.us/j/81234567890 or mail help@zoom.us", [.zoom]),
        ] as [(String?, String?, [CallApps.Service])])
    func anEventNamesItsServiceByItsLinkOrLocation(
        location: String?, notes: String?, services: [CallApps.Service]
    ) {
        let event = CalendarEvent(
            title: "Call", start: Self.start, end: Self.start, origin: .own, location: location,
            notes: notes)
        #expect(event.services == Set(services))
    }

    static func runs(_ service: CallApps.Service, in app: String) -> Bool {
        service.runs(in: app, isBrowser: Browsers.contains(app))
    }

    // ADR 0017 D27
    // ADR 0017 D54
    @Test func anAskIsNamedOnlyByAnEventLinkedToACallTheAppRuns() {
        func asked(_ location: String?, notes: String? = nil, in app: String) -> String? {
            let review = Self.event(
                "Design review", from: -5, to: 25, location: location, notes: notes)
            return EventMatch.askedEvent(
                at: Self.start, in: app, isBrowser: Browsers.contains(app), among: [review])?.title
        }
        let teams = "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc"
        #expect(asked(nil, in: Self.zoomApp) == nil)
        #expect(asked("Room 4", in: Self.browser) == nil)
        #expect(asked(Self.zoomLink, in: Self.zoomApp) == "Design review")
        #expect(asked(Self.zoomLink, in: Self.browser) == "Design review")
        #expect(asked(Self.zoomLink, in: Self.slack) == nil)
        #expect(asked(nil, notes: Self.meetLink, in: Self.browser) == "Design review")
        #expect(asked(nil, notes: Self.meetLink, in: Self.zoomApp) == nil)
        #expect(asked(teams, in: "com.microsoft.teams2") == "Design review")
        #expect(asked(teams, in: Self.browser) == "Design review")
    }

    // ADR 0017 D54
    @Test(arguments: [(-15.0, true), (-15.1, false), (2.0, true), (2.1, false)])
    func anAskIsNamedByAnEventBegunUpToFifteenMinutesOrStartingWithinTwo(
        minutes: Double, names: Bool
    ) {
        let review = Self.event(
            "Design review", from: minutes, to: minutes + 30, location: Self.zoomLink)
        let named = EventMatch.askedEvent(
            at: Self.start, in: Self.zoomApp, isBrowser: false, among: [review])
        #expect((named != nil) == names)
    }

    static func ahead(_ events: [CalendarEvent], hours: Double = 7 * 24) -> [String] {
        EventMatch.meetings(
            from: start, until: start.addingTimeInterval(hours * 3600), among: events
        ).map(\.title)
    }

    // ADR 0017 D61
    @Test func theMeetingsAheadAreTheOnesThatNameACallSoonestFirst() {
        let events = [
            Self.event("Kestrel standup", from: 1440, to: 1455),
            Self.event("Offsite", from: 0, to: 600, isAllDay: true),
            Self.event("Called off", from: 10, to: 40, isCanceled: true),
            Self.event("Lunch", from: 20, to: 50, isFree: true),
            Self.event("Focus time", from: 30, to: 60, attendees: []),
            Self.event("Said no", from: 40, to: 70, attendees: [Self.you(.declined)]),
            Self.event("Choir", from: 45, to: 75, origin: Origin(isSubscribed: true)),
            Self.event("Roadmap review", from: 90, to: 120),
            Self.event("Next month", from: 60 * 24 * 8, to: 60 * 24 * 8 + 30),
        ]
        #expect(Self.ahead(events) == ["Roadmap review", "Kestrel standup"])
        #expect(Self.ahead(events, hours: 2) == ["Roadmap review"])
        #expect(Self.ahead([]).isEmpty)
    }

    // ADR 0017 D61
    @Test(arguments: [(0.0, true), (-15.0, true), (-15.1, false)])
    func aMeetingThatHasBegunIsAheadWhileALateCallStillTakesItsName(
        minutes: Double, isAhead: Bool
    ) {
        let begun = Self.event("Roadmap review", from: minutes, to: 30)
        #expect(Self.ahead([begun]) == (isAhead ? ["Roadmap review"] : []))
        #expect(Self.held([begun]) == (isAhead ? ["Roadmap review"] : []))
    }

    static func held(_ events: [CalendarEvent]) -> [String] {
        EventMatch.ahead(from: start, until: start.addingTimeInterval(7 * 86_400), among: events)
            .map(\.title)
    }

    // ADR 0017 D61
    @Test func meetingsAtOnceAreHeldThoughNeitherNamesACall() {
        let review = Self.event("Roadmap review", from: 60, to: 90, id: "review")
        let sync = Self.event("Design sync", from: 60, to: 90)
        let focus = Self.event("Focus time", from: 60, to: 90, attendees: [])
        let nextMonth = Self.event("Next month", from: 60 * 24 * 8, to: 60 * 24 * 8 + 30)
        #expect(Self.ahead([review, sync]).isEmpty)
        #expect(Self.held([review, sync, focus, nextMonth]) == ["Roadmap review", "Design sync"])
        let declined = Self.event(
            "Roadmap review", from: 60, to: 90, attendees: [Self.you(.declined)], id: "review")
        #expect(Self.held([review, declined]).isEmpty, "a decline on one calendar counts for both")
    }

    // ADR 0017 D61
    @Test func twoMeetingsAtOnceAreNeitherAheadSinceNeitherNamesACall() {
        let review = Self.event("Roadmap review", from: 60, to: 90, location: Self.zoomLink)
        let sync = Self.event("Design sync", from: 60, to: 90, notes: Self.meetLink)
        let later = Self.event("Kestrel standup", from: 180, to: 195)
        #expect(Self.ahead([review, sync, later]) == ["Kestrel standup"])
        #expect(Self.ahead([review, later]) == ["Roadmap review", "Kestrel standup"])
    }

    // ADR 0017 D61
    @Test func aMeetingOnTwoCalendarsIsAheadOnceAndNotAtAllOnceDeclinedOnOne() {
        let own = Self.event("Roadmap review", from: 60, to: 90, id: "review")
        let team = Self.event(
            "Roadmap review", from: 60, to: 90, origin: Origin(), id: "review")
        let declined = Self.event(
            "Roadmap review", from: 60, to: 90, attendees: [Self.you(.declined)] + Self.others(1),
            id: "review")
        #expect(Self.ahead([own, team]) == ["Roadmap review"])
        #expect(Self.ahead([own, declined]).isEmpty)
    }

    // ADR 0017 D61
    @Test func everyMeetingAheadNamesTheCallHeldInItsAppAtItsStart() {
        let day = (0..<24).map { index in
            Self.event(
                "Meeting \(index)", from: Double(index * 25), to: Double(index * 25 + 40),
                location: index.isMultiple(of: 3) ? nil : Self.zoomLink)
        }
        let ahead = EventMatch.meetings(
            from: Self.start, until: Self.start.addingTimeInterval(86_400), among: day)
        #expect(!ahead.isEmpty)
        for event in ahead {
            #expect(
                EventMatch.event(
                    recordingAt: event.start, in: Self.zoomApp, isBrowser: false, among: day)
                    == event)
        }
    }

    @Test func aServiceRunsInItsOwnAppOrAKnownBrowser() {
        #expect(Self.runs(.meet, in: Self.browser))
        #expect(Self.runs(.meet, in: "com.apple.Safari"))
        #expect(!Self.runs(.meet, in: Self.zoomApp))
        #expect(Self.runs(.zoom, in: Self.zoomApp))
        #expect(Self.runs(.zoom, in: "com.google.Chrome.canary"))
        #expect(Self.runs(.teams, in: "com.microsoft.teams2"))
        #expect(!Self.runs(.teams, in: "com.apple.FaceTime"))
        #expect(!Self.runs(.facetime, in: Self.browser))
        for app in [Self.slack, "com.hnc.Discord", "com.example.unknown"] {
            #expect(!Self.runs(.meet, in: app), "\(app) runs no browser call")
            #expect(!Self.runs(.zoom, in: app), "\(app) runs no browser call")
        }
    }

    // ADR 0005 D13
    @Test func aCallInABrowserOffTheListMatchesItsEvent() {
        let event = Self.event("Kestrel standup", from: -5, to: 25, notes: Self.meetLink)
        let ember = "com.example.ember"
        #expect(
            EventMatch.event(recordingAt: Self.start, in: ember, isBrowser: true, among: [event])?
                .title == "Kestrel standup")
        #expect(
            EventMatch.event(recordingAt: Self.start, in: ember, isBrowser: false, among: [event])
                == nil)
    }
}
