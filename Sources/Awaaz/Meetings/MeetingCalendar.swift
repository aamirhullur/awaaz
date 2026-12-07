import AwaazMeetings
import Foundation

nonisolated enum CalendarAccess: Equatable, Sendable {
    case undecided
    case granted
    case denied
}

// ADR 0017 D29
nonisolated protocol MeetingCalendar: Sendable {
    func access() async -> CalendarAccess
    func requestAccess() async -> CalendarAccess
    func events(from start: Date, to end: Date) async -> [CalendarEvent]
}

nonisolated struct NoCalendar: MeetingCalendar {
    func access() async -> CalendarAccess { .denied }

    func requestAccess() async -> CalendarAccess { .denied }

    func events(from start: Date, to end: Date) async -> [CalendarEvent] { [] }
}
