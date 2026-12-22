import SwiftUI

nonisolated enum LineSpot: Hashable {
    case talk(UUID)
    case call(UUID)
    case turn(UUID, Int64)
    case event(String)
}

// ADR 0011 D404
struct LineScroll: Equatable {
    let spot: LineSpot
    let count: Int
    // ADR 0011 D417
    let isAtOnce: Bool
    // ADR 0011 D404
    let isInSight: Bool
}

// ADR 0011 D403
struct LineScene: Equatable {
    var days: [LineDay] = []
    var shown = 0
    var now = Date.distantPast
    var focus: LineCall?
    var lit: LineSpot?
    var hovered: LineSpot?
    var hits: [LineHit] = []
    // ADR 0011 D417
    var isPicking = false

    func geometry(width: CGFloat, zoom: LineZoom) -> LineGeometry {
        let day = days.indices.contains(shown) ? marks(days[shown]) : []
        var callHours: ClosedRange<Double>?
        if let focus, days.indices.contains(shown) {
            let start = days[shown].hour(focus.start)
            callHours = start...(start + focus.length / 3600)
        }
        return LineGeometry(
            width: width, zoom: zoom, dayHours: LineGeometry.hours(of: day),
            weekHours: LineGeometry.hours(of: days.flatMap(marks)), callHours: callHours)
    }

    private func marks(_ day: LineDay) -> [Double] {
        let hours =
            day.talks.map { day.hour($0.startedAt) }
            + day.calls.flatMap { [day.hour($0.start), day.hour($0.end)] }
            + day.events.flatMap { [day.hour($0.start), day.hour($0.end)] }
        let now = day.hour(now)
        return (hours + (now >= 0 && now < 24 ? [now] : [])).map { min($0, 24) }
    }

    func isMarked(_ spot: LineSpot) -> Bool { spot == lit || spot == hovered }

    // ADR 0011 D404
    func row(at y: CGFloat, in geometry: LineGeometry) -> Int {
        geometry.zoom.week > 0.5 ? geometry.weekRow(at: y, of: days.count) : shown
    }

    // ADR 0011 D404
    func spot(at point: CGPoint, in geometry: LineGeometry) -> LineSpot? {
        let index = row(at: point.y, in: geometry)
        guard days.indices.contains(index) else { return nil }
        let day = days[index]
        let hour = geometry.hour(at: point.x)
        if geometry.zoom.call > 0.5 {
            guard let focus else { return nil }
            return focus.turn(at: (hour - day.hour(focus.start)) * 3600)
                .map { .turn(focus.id, $0.id) }
        }
        let slop = geometry.hour(at: point.x + Brand.Line.callInset) - hour
        func covers(_ start: Date, _ end: Date) -> Bool {
            hour >= day.hour(start) - slop && hour <= day.hour(end) + slop
        }
        if let call = day.calls.first(where: { covers($0.start, $0.end) }) {
            return .call(call.id)
        }
        if let event = day.events.first(where: { $0.end > now && covers($0.start, $0.end) }) {
            return .event(event.id)
        }
        let near = day.talks.map { row in
            (
                away: abs(geometry.x(day.hour(row.startedAt)) - point.x)
                    - geometry.talkHalf(seconds: row.duration.seconds), id: row.id
            )
        }
        .min { $0.away < $1.away }
        guard let near, near.away < Brand.Line.hitSlop else { return nil }
        return .talk(near.id)
    }

    struct Tip: Equatable {
        let about: String
        let text: String
    }

    func tip(for spot: LineSpot) -> Tip? {
        func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        switch spot {
        case .talk(let id):
            return days.lazy.flatMap(\.talks).first { $0.id == id }.map {
                Tip(about: "\($0.time), \($0.appLabel)", text: $0.finalText)
            }
        case .call(let id):
            return days.lazy.flatMap(\.calls).first { $0.id == id }.map {
                Tip(
                    about: "\(time($0.start)), \(MeetingListRow.durationLabel($0.length))",
                    text: $0.company.map { company in "With \(company)" } ?? $0.title)
            }
        case .turn(let id, let turn):
            guard let call = days.lazy.flatMap(\.calls).first(where: { $0.id == id }),
                let said = call.turns.first(where: { $0.id == turn })
            else { return nil }
            return Tip(
                about: "\(call.name(of: said)), \(MeetingConversation.clock(said.start))",
                text: said.text)
        case .event(let id):
            return days.lazy.flatMap(\.events).first { $0.id == id }.map {
                Tip(about: "\(time($0.start)), from your calendar", text: $0.title)
            }
        }
    }
}
