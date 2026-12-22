import AwaazMeetings
import Foundation

// ADR 0017 D61
nonisolated enum NextCall: Hashable {
    case unread
    case everyCalendarOff
    case nothingAhead
    case overlapping
    case meeting(Meeting)

    struct Meeting: Hashable {
        let title: String?
        let start: Date
        let people: [String]
        let invited: String?
        let calendarID: String?

        init(_ event: CalendarEvent) {
            title = MeetingEventContext(event).title
            start = event.start
            people = MeetingEventContext.others(in: event)
            invited = MeetingEventContext.invited(in: event)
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
    static func promise(titled: Bool, invited: String?, people: Int) -> String {
        switch (titled, invited) {
        case (true, let name?): "Awaaz will give this call its title and \(name)'s name."
        case (false, let name?): "Awaaz will name \(name) in this call."
        case (true, nil) where people > 0:
            "Awaaz will give this call its title, and can suggest who is who after it."
        case (true, nil): "Awaaz will give this call its title."
        case (false, nil) where people > 0: "Awaaz can suggest who is who after this call."
        case (false, nil): "This meeting has no title and names no one yet."
        }
    }

    // ADR 0017 D61
    static func count(_ meetings: Int) -> String {
        let count =
            switch meetings {
            case 0: "No meetings"
            case 1: "1 meeting"
            default: "\(meetings) meetings"
            }
        return "\(count), next 7 days"
    }
}
