import AwaazMeetings
import Foundation

nonisolated enum CalendarAccess: Equatable, Sendable {
    case undecided
    case granted
    // ADR 0017 D29
    case addOnly
    case denied
}

// ADR 0017 D29
nonisolated protocol MeetingCalendar: Sendable {
    func access() async -> CalendarAccess
    func requestAccess() async -> CalendarAccess
    // ADR 0017 D60
    func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent]
    // ADR 0017 D60
    func accounts() async -> [CalendarAccount]
    // ADR 0017 D63
    func changes() -> AsyncStream<Void>
}

nonisolated struct NoCalendar: MeetingCalendar {
    func access() async -> CalendarAccess { .denied }

    func requestAccess() async -> CalendarAccess { .denied }

    func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent] { [] }

    func accounts() async -> [CalendarAccount] { [] }

    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}
