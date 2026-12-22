import AwaazMeetings
import Foundation
import Synchronization

@testable import Awaaz

nonisolated final class CountingCalendar: MeetingCalendar {
    private struct State {
        var access: CalendarAccess
        var accounts: [CalendarAccount]
        var checked = 0
    }

    private let state: Mutex<State>
    private let events: [CalendarEvent]

    init(
        access: CalendarAccess, accounts: [CalendarAccount] = [], events: [CalendarEvent] = []
    ) {
        state = Mutex(State(access: access, accounts: accounts))
        self.events = events
    }

    var checked: Int { state.withLock { $0.checked } }

    func answer(_ access: CalendarAccess) {
        state.withLock { $0.access = access }
    }

    func add(_ account: CalendarAccount) {
        state.withLock { $0.accounts.append(account) }
    }

    func access() async -> CalendarAccess {
        state.withLock { state in
            state.checked += 1
            return state.access
        }
    }

    func requestAccess() async -> CalendarAccess {
        state.withLock { state in
            if state.access == .undecided, !state.accounts.isEmpty { state.access = .granted }
            return state.access
        }
    }

    func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent] {
        let listed = Set(state.withLock { $0.accounts }.flatMap(\.calendars).map(\.id))
        return events.filter { event in
            event.calendarID.map { listed.contains($0) && !off.contains($0) } ?? true
        }
    }

    func accounts() async -> [CalendarAccount] {
        state.withLock { $0.accounts }
    }

    // ADR 0017 D63
    func changes() -> AsyncStream<Void> {
        AsyncStream { $0.yield() }
    }
}
