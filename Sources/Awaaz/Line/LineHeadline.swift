import Foundation

// ADR 0011 D409
struct LineHeadline: Equatable {
    let title: String
    let lead: String?
    var leftOpen: String?
    var leftOpenAt: LineSpot?
}

extension LineModel {
    // ADR 0011 D409
    func headline(at now: Date) -> LineHeadline {
        let day = shown
        let isToday = day.day == today
        if isToday, let next = next(after: now) {
            let open = leftOpen(with: next.people)
            return LineHeadline(
                title: "\(next.title) \(Self.soon(next.start, from: now))",
                lead: next.people.isEmpty
                    ? "From your calendar."
                    : "With \(next.people.formatted(.list(type: .and))).",
                leftOpen: open?.said.text, leftOpenAt: open.map { .turn($0.call.id, $0.said.turn) })
        }
        return LineHeadline(
            title: isToday ? "Today so far" : day.day.formatted(.dateTime.weekday(.wide)),
            lead: Self.count(calls: day.calls.count, takes: day.talks.count))
    }

    static func soon(_ start: Date, from now: Date) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 1 { return "in a minute" }
        if minutes < 60 { return "in \(minutes) minutes" }
        return "at \(start.formatted(date: .omitted, time: .shortened))"
    }

    // ADR 0011 D409
    static func count(calls: Int, takes: Int) -> String? {
        let parts = [
            calls == 0 ? nil : calls == 1 ? "1 call" : "\(calls) calls",
            takes == 0
                ? nil : takes == 1 ? "1 thing you dictated" : "\(takes) things you dictated",
        ]
        .compactMap(\.self)
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and)) + "."
    }
}
