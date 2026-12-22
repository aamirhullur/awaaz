import AwaazMeetings
import AwaazTestSupport
import Dispatch
import EventKit
import Foundation
import SwiftUI
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0017 D26
@Suite struct SystemCalendarTests {
    typealias Response = CalendarEvent.Attendee.Response

    @Test(
        arguments: [
            (EKParticipantStatus.accepted, false, Response.accepted),
            (.tentative, false, .tentative),
            (.pending, false, .unanswered),
            (.unknown, false, .unanswered),
            (.declined, false, .declined),
            (.delegated, false, .declined),
            (.completed, false, .accepted),
            (.inProcess, false, .accepted),
            (.unknown, true, .accepted),
            (.pending, true, .accepted),
            (.tentative, true, .accepted),
            (.declined, true, .declined),
        ] as [(EKParticipantStatus, Bool, Response)])
    func anInviteesAnswerIsReadFromTheirStatus(
        status: EKParticipantStatus, organizes: Bool, answer: Response
    ) {
        #expect(Response(status, organizes: organizes) == answer)
    }

    // ADR 0017 D29
    @Test(
        arguments: [
            (EKAuthorizationStatus.fullAccess, CalendarAccess.granted),
            (.notDetermined, .undecided),
            (.writeOnly, .addOnly),
            (.denied, .denied),
            (.restricted, .denied),
        ] as [(EKAuthorizationStatus, CalendarAccess)])
    func onlyFullAccessReadsTheCalendar(status: EKAuthorizationStatus, access: CalendarAccess) {
        #expect(SystemCalendar.access(status) == access)
    }

    // ADR 0017 D60
    @Test func aCalendarWithNoColorYetIsListedInGray() {
        #expect(CalendarAccount.Listed(id: "new", name: "New", cgColor: nil).color == .gray)
    }

    // ADR 0017 D60
    @Test func theCalendarsThatAreOffReachTheReader() async {
        let calendar = SystemCalendar(
            status: { .granted }, ask: {},
            read: { start, end, off in
                off.sorted().map {
                    CalendarEvent(title: $0, start: start, end: end, origin: .own)
                }
            },
            list: { [] }, watch: { AsyncStream { $0.finish() } })
        let start = Date(timeIntervalSinceReferenceDate: 812_000_000)
        let read = await calendar.events(
            from: start, to: start.addingTimeInterval(60), off: ["home", "choir"])
        #expect(read.map(\.title) == ["choir", "home"])
    }

    // ADR 0017 D60
    // ADR 0017 D66
    @Test(
        arguments: [
            (EKSourceType.local, "Default", CalendarAccount.Kind.onMyMac, "On My Mac"),
            (.calDAV, "iCloud", .iCloud, "iCloud"),
            (.mobileMe, "MobileMe", .iCloud, "MobileMe"),
            (.calDAV, "nora@fernwood.example", .other, "nora@fernwood.example"),
            (.exchange, "Fernwood", .other, "Fernwood"),
        ] as [(EKSourceType, String, CalendarAccount.Kind, String)])
    func anAccountIsICloudOnThisMacOrAnother(
        type: EKSourceType, title: String, kind: CalendarAccount.Kind, name: String
    ) {
        let account = CalendarAccount(id: "1", type: type, title: title, calendars: [])
        #expect(account.kind == kind)
        #expect(account.name == name)
    }

    // ADR 0017 D60
    @Test func anAccountOfAnotherKindComesFirstAndThisMacsOwnLast() {
        let accounts = [
            CalendarAccount(id: "1", name: "On My Mac", kind: .onMyMac, calendars: []),
            CalendarAccount(id: "2", name: "iCloud", kind: .iCloud, calendars: []),
            CalendarAccount(id: "3", name: "Fernwood 10", kind: .other, calendars: []),
            CalendarAccount(id: "4", name: "Fernwood 9", kind: .other, calendars: []),
        ]
        #expect(CalendarAccount.inOrder(accounts).map(\.id) == ["4", "3", "2", "1"])
    }

    // ADR 0017 D61
    @Test func anEventsGuestsReadInOneOrderHoweverTheyAreHanded() {
        let guests = [
            CalendarEvent.Attendee(name: "tom becker", email: "tom@kestrel.example"),
            CalendarEvent.Attendee(name: "Ines Okafor", email: "ines@kestrel.example"),
            CalendarEvent.Attendee(name: nil, email: "lena@kestrel.example"),
            CalendarEvent.Attendee(name: "Ines Okafor", email: "ines@fernwood.example"),
        ]
        let read = guests.indices.map { turn in
            CalendarEvent.Attendee.inOrder(Array(guests[turn...] + guests[..<turn])).map(\.email)
        }
        let order = [
            "ines@fernwood.example", "ines@kestrel.example", "lena@kestrel.example",
            "tom@kestrel.example",
        ]
        #expect(read == Array(repeating: order, count: guests.count))
    }

    // ADR 0012 D65
    // ADR 0013 D354
    @MainActor @Test
    func aHeldCalendarReadHoldsNoPoolThread() async throws {
        let service = HeldCalendar(events: MeetingCalendarTests.around)
        try await MeetingCoordinatorTests().withCall(calendar: service.calendar) { call in
            try await call.start()
            try #require(await eventually { service.holding || service.onPool > 0 })
            #expect(service.onPool == 0, "the access check or the read ran on the Swift pool")
            service.release()
            try #require(await eventually { call.meetings.eventContext != nil })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.title == MeetingCalendarTests.title)
        }
        #expect(service.held == 1)
        #expect(service.onPool == 0)
    }
}

private nonisolated final class HeldCalendar: Sendable {
    private struct State {
        var holding = false
        var held = 0
        var onPool = 0
    }

    private let state = Mutex(State())
    private let gate = DispatchSemaphore(value: 0)
    private let events: @Sendable (Date) -> [CalendarEvent]

    init(events: @escaping @Sendable (Date) -> [CalendarEvent]) {
        self.events = events
    }

    var holding: Bool { state.withLock { $0.holding } }
    var held: Int { state.withLock { $0.held } }
    var onPool: Int { state.withLock { $0.onPool } }

    var calendar: SystemCalendar {
        SystemCalendar(
            status: { [self] in
                _ = poolIssue("access check")
                return .granted
            },
            ask: {},
            read: { [self] start, _, _ in
                hold()
                return events(start)
            },
            list: { [] },
            watch: { AsyncStream { $0.finish() } })
    }

    func release() { gate.signal() }

    private func poolIssue(_ what: String) -> Bool {
        guard onSwiftPool else { return false }
        Issue.record("a calendar \(what) would hold a thread of the Swift pool")
        state.withLock { $0.onPool += 1 }
        return true
    }

    private func hold() {
        guard !poolIssue("read") else { return }
        state.withLock { state in
            state.holding = true
            state.held += 1
        }
        if !gate.waitForRealWork() { Issue.record("a held calendar read was never released") }
        state.withLock { $0.holding = false }
    }
}
