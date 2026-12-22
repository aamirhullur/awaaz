import AwaazStore
import Foundation

// ADR 0011 D410
nonisolated struct LineSearch: Sendable {
    struct Place: Equatable, Sendable {
        var talks: SearchPlace? = .newest
        var calls: SearchPlace? = .newest

        var isOver: Bool { talks == nil && calls == nil }
    }

    struct Stretch: Sendable {
        let hits: [LineHit]
        let next: Place
    }

    static let talksAtOnce = 400
    static let callsAtOnce = 20

    let finder: LineFinder
    let store: TakeStore

    // ADR 0011 D410
    @concurrent static func hits(of finder: LineFinder, in days: [LineDay]) async -> [LineHit] {
        finder.hits(in: days)
    }

    // ADR 0011 D410
    @concurrent func hits(from place: Place, outside week: DateInterval) async throws -> Stretch {
        let words = finder.sought
        let (talks, calls) = try await store.onQueue { store in
            (
                try place.talks.map {
                    try store.takes(holding: words, limit: Self.talksAtOnce, from: $0)
                },
                try place.calls.map {
                    try store.meetings(holding: words, limit: Self.callsAtOnce, from: $0)
                }
            )
        }
        let read = LineDay(
            day: week.start,
            talks: (talks?.found ?? []).map(HistoryRow.init).filter { !$0.isAQuestion },
            calls: (calls?.found ?? []).map { LineCall(MeetingConversation($0)) })
        let hits = finder.hits(in: [read]).filter { hit in
            hit.day < week.start || hit.day >= week.end
        }
        return Stretch(hits: hits, next: Place(talks: talks?.next, calls: calls?.next))
    }
}
