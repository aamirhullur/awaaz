import AwaazMeetings
import AwaazTestSupport
import Dispatch
import EventKit
import Foundation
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
            (.writeOnly, .denied),
            (.denied, .denied),
            (.restricted, .denied),
        ] as [(EKAuthorizationStatus, CalendarAccess)])
    func onlyFullAccessReadsTheCalendar(status: EKAuthorizationStatus, access: CalendarAccess) {
        #expect(SystemCalendar.access(status) == access)
    }

    // ADR 0012 D65
    @MainActor @Test(.timeLimit(.minutes(1)))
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
            read: { [self] start, _ in
                hold()
                return events(start)
            })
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
