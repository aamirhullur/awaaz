import AwaazMeetings
import Foundation

// ADR 0017 D61
nonisolated enum NextCall: Hashable {
    case unread
    case everyCalendarOff
    case nothingAhead
    case meeting(Meeting)

    struct Meeting: Hashable {
        let title: String?
        let start: Date
        let people: [String]
        let calendarID: String?

        init(_ event: CalendarEvent) {
            title = MeetingEventContext(event).title
            start = event.start
            people = MeetingEventContext.others(in: event)
            calendarID = event.calendarID
        }
    }

    static let shownPeople = 4

    // ADR 0017 D61
    static func howSoon(_ start: Date, from now: Date, calendar: Calendar) -> String {
        let seconds = start.timeIntervalSince(now)
        guard seconds > 0 else { return "now" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 120 { return "in \(minutes) min" }
        let days =
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: start)
            ).day ?? 0
        switch days {
        case ..<1: return "in \(Int((seconds / 3600).rounded())) hr"
        case 1: return "tomorrow"
        case 2..<7:
            var weekday = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            weekday = weekday.weekday(.wide)
            return start.formatted(weekday)
        default: return "in \(days) days"
        }
    }

    static func with(_ people: [String]) -> String? {
        guard !people.isEmpty else { return nil }
        let more = people.count - shownPeople
        let shown = more > 0 ? people.prefix(shownPeople) + ["\(more) more"] : people[...]
        return "With \(shown.formatted(.list(type: .and)))"
    }

    // ADR 0017 D61
    static func promise(titled: Bool, people: Int) -> String {
        let look =
            people == 1 ? "look for this person in it" : "look for these \(people) people in it"
        return switch (titled, people) {
        case (true, 0): "Awaaz will give this call its title."
        case (true, _): "Awaaz will give this call its title and \(look)."
        case (false, 0): "This meeting has no title and names no one yet."
        case (false, _): "Awaaz will \(look)."
        }
    }

    static func count(_ meetings: Int) -> String {
        switch meetings {
        case 0: "No meetings"
        case 1: "1 meeting this week"
        default: "\(meetings) meetings this week"
        }
    }
}
