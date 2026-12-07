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

    static func people(_ count: Int) -> [CalendarEvent.Attendee] {
        [CalendarEvent.Attendee(name: "Mira Castellanos", email: nil, isYou: true)]
            + others(count - 1)
    }

    static func event(
        _ title: String, from minutes: Double, to end: Double, people count: Int = 2,
        origin: Origin = .own, location: String? = nil, notes: String? = nil,
        isAllDay: Bool = false, isCanceled: Bool = false, isFree: Bool = false,
        attendees: [CalendarEvent.Attendee]? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            title: title, start: start.addingTimeInterval(minutes * 60),
            end: start.addingTimeInterval(end * 60), origin: origin, isAllDay: isAllDay,
            isCanceled: isCanceled, isFree: isFree, location: location, notes: notes,
            attendees: attendees ?? people(count))
    }

    static func match(_ events: [CalendarEvent], in app: String = browser) -> String? {
        EventMatch.event(recordingAt: start, in: app, among: events)?.title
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
            Self.event("Platform sync", from: -10, to: 50, people: 6),
            Self.event("Tamsin / Ravi 1:1", from: 5, to: 35, people: 2),
        ]
        #expect(Self.match(joinedLate) == "Platform sync")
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

    @Test func freeTimeAndOtherPeoplesEventsNeverMatch() {
        let events = [
            Self.event("Lunch", from: -5, to: 55, isFree: true),
            Self.event("Board prep", from: -2, to: 58, attendees: Self.others(12)),
        ]
        #expect(Self.match(events) == nil)
        #expect(Self.match(events + [Self.event("Mine", from: 0, to: 30, attendees: [])]) == "Mine")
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
            "Interview with Jane Smith", from: 3, to: 48, origin: origin, attendees: [])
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
                CalendarEvent.Attendee(name: "Me", email: nil, isYou: true, declined: true)
            ]
        let events = [
            Self.event("Offsite", from: -600, to: 840, people: 20, isAllDay: true),
            Self.event(
                "Declined review", from: -5, to: 25, notes: Self.meetLink, attendees: declined),
            Self.event("Canceled sync", from: 2, to: 30, people: 9, isCanceled: true),
        ]
        #expect(Self.match(events) == nil)
        #expect(Self.match(events + [Self.event("Kept", from: 0, to: 30, people: 1)]) == "Kept")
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
            Self.event("Zoom intro", from: 3, to: 30, people: 2, location: Self.zoomLink),
        ]
        #expect(Self.match(events, in: Self.zoomApp) == "Zoom intro")
        #expect(Self.match(events, in: Self.browser) == "Meet standup")
    }

    @Test func aLinkToAnotherServiceCountsAgainstTheEvent() {
        let events = [
            Self.event("Meet review", from: -5, to: 25, people: 8, notes: Self.meetLink),
            Self.event("Pricing chat", from: -2, to: 28, people: 3),
        ]
        #expect(Self.match(events, in: Self.zoomApp) == "Pricing chat")
        #expect(Self.match(events, in: Self.browser) == "Meet review")
    }

    @Test func aHuddleInSlackIsNotAZoomOrMeetCall() {
        let events = [
            Self.event("Zoom sync", from: 2, to: 32, location: Self.zoomLink),
            Self.event("Design chat", from: 4, to: 34),
        ]
        #expect(Self.match(events, in: Self.slack) == "Design chat")
        #expect(Self.match(events, in: Self.browser) == "Zoom sync")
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
            ("Microsoft Teams Meeting", nil, [CallService.teams]),
            (nil, "Join: https://meet.google.com/abc-defg-hij?authuser=0", [.meet]),
            ("https://us02web.zoom.us/j/81234567890?pwd=x", nil, [.zoom]),
            (nil, "https://kestrel.webex.com/meet/mira", [.webex]),
            (nil, "Join on teams.microsoft.com/l/meetup-join/19%3a", [.teams]),
            ("Room 4B", "we can zoom out on the roadmap", []),
            (nil, "https://notzoom.us/j/1", []),
            ("Zoom", "or dial in", [.zoom]),
        ] as [(String?, String?, [CallService])])
    func anEventNamesItsServiceByItsLinkOrLocation(
        location: String?, notes: String?, services: [CallService]
    ) {
        let event = CalendarEvent(
            title: "Call", start: Self.start, end: Self.start, origin: .own, location: location,
            notes: notes)
        #expect(event.services == Set(services))
    }

    // ADR 0017 D27
    @Test func aServiceRunsInItsOwnAppOrAKnownBrowser() {
        #expect(CallService.meet.runs(in: Self.browser))
        #expect(CallService.meet.runs(in: "com.apple.Safari"))
        #expect(!CallService.meet.runs(in: Self.zoomApp))
        #expect(CallService.zoom.runs(in: Self.zoomApp))
        #expect(CallService.zoom.runs(in: "com.google.Chrome.canary"))
        #expect(CallService.teams.runs(in: "com.microsoft.teams2"))
        #expect(!CallService.teams.runs(in: "com.apple.FaceTime"))
        #expect(!CallService.facetime.runs(in: Self.browser))
        for app in [Self.slack, "com.hnc.Discord", "com.example.unknown"] {
            #expect(!CallService.meet.runs(in: app), "\(app) runs no browser call")
            #expect(!CallService.zoom.runs(in: app), "\(app) runs no browser call")
        }
    }
}
