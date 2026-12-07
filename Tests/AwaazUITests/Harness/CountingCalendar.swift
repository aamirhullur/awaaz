import AwaazMeetings
import Foundation
import Synchronization

@testable import Awaaz

nonisolated final class CountingCalendar: MeetingCalendar {
    private struct State {
        var access: CalendarAccess
        var checked = 0
    }

    private let state: Mutex<State>

    init(access: CalendarAccess) {
        state = Mutex(State(access: access))
    }

    var checked: Int { state.withLock { $0.checked } }

    func answer(_ access: CalendarAccess) {
        state.withLock { $0.access = access }
    }

    func access() async -> CalendarAccess {
        state.withLock { state in
            state.checked += 1
            return state.access
        }
    }

    func requestAccess() async -> CalendarAccess {
        state.withLock { $0.access }
    }

    func events(from start: Date, to end: Date) async -> [CalendarEvent] { [] }
}
