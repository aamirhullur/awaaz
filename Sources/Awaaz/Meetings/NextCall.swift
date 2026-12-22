import AwaazMeetings
import Foundation

// ADR 0017 D61
nonisolated enum NextCall: Hashable {
    case unread
    case everyCalendarOff
    case onlyInCalendarsOff
    case nothingAhead
    case overlapping(acrossCalendars: Bool)
    case meeting(Meeting)

    struct Meeting: Hashable {
        let title: String?
        let start: Date
        let people: [String]
        let unnamed: Int
        let invited: String?
        let calendarID: String?

        init(_ event: CalendarEvent) {
            let others = MeetingEventContext.others(in: event)
            title = MeetingEventContext(event).title
            start = event.start
            people = others.names
            unnamed = others.unnamed
            invited = MeetingEventContext.invited(in: event)
            calendarID = event.calendarID
        }
    }

    static let shownPeople = 4

    // ADR 0017 D61
    static func first(
        from now: Date, until end: Date, among events: [CalendarEvent]
    ) -> NextCall? {
        let clear = EventMatch.meetings(from: now, until: end, among: events).first
        let ahead = EventMatch.ahead(from: now, until: end, among: events)
            .sorted { $0.start < $1.start }
        let unclear = ahead.first {
            $0.start < (clear?.start ?? end) && !isNamed($0, at: now, among: events)
        }
        if let clear, unclear == nil { return .meeting(Meeting(clear)) }
        guard let event = unclear ?? ahead.first else { return nil }
        let isClearAlone = Set(ahead.map(\.calendarID)).contains { calendar in
            isNamed(event, at: now, among: events.filter { $0.calendarID == calendar })
        }
        return .overlapping(acrossCalendars: isClearAlone)
    }

    // ADR 0017 D61
    private static func isNamed(
        _ event: CalendarEvent, at now: Date, among events: [CalendarEvent]
    ) -> Bool {
        EventMatch.event(
            recordingAt: max(now, event.start), in: nil, isBrowser: false,
            among: events.filter { $0.start < event.end }) != nil
    }

    // ADR 0017 D61
    var words: (title: String, note: String)? {
        switch self {
        case .unread, .meeting: nil
        case .everyCalendarOff:
            ("Every calendar is off", "Turn one on below and its next meeting shows here.")
        case .onlyInCalendarsOff:
            (
                "No calls in the calendars that are on",
                "A calendar that is off has meetings in the next 7 days. Turn it on below and its next meeting shows here."
            )
        case .nothingAhead:
            (
                "No calls in the next 7 days",
                "The calendars below are connected. Your next meeting with other people shows here."
            )
        case .overlapping(let acrossCalendars):
            (
                "Your next meetings overlap",
                "With two at one time, Awaaz may not know which one your call is, and then gives it no title."
                    + (acrossCalendars
                        ? " Turning off a calendar you do not need can help." : "")
            )
        }
    }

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

    // ADR 0017 D61
    static func with(_ people: [String], unnamed: Int) -> String? {
        let shown = Array(people.prefix(shownPeople))
        let more = people.count - shown.count + unnamed
        switch (shown.isEmpty, more) {
        case (true, 0): return nil
        case (true, 1): return "With 1 guest"
        case (true, _): return "With \(more) guests"
        case (false, _):
            let rest = more > 0 ? ["\(more) more"] : []
            return "With \((shown + rest).formatted(.list(type: .and)))"
        }
    }

    // ADR 0017 D61
    static func promise(titled: Bool, invited: String?, people: Int) -> String {
        switch (titled, invited) {
        case (true, let name?):
            "If you keep this call, Awaaz gives it this title and \(name)'s name."
        case (false, let name?): "If you keep this call, Awaaz names \(name) in it."
        case (true, nil) where people > 0:
            "If you keep this call, Awaaz gives it this title, and can suggest who is who after it."
        case (true, nil): "If you keep this call, Awaaz gives it this title."
        case (false, nil) where people > 0:
            "If you keep this call, Awaaz can suggest who is who after it."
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
