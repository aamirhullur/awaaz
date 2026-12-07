import Foundation

/// Picks the calendar event a recording is, from the events around its start.
public enum EventMatch {
    // ADR 0017 D26
    /// How long after a recording starts an event may begin and still be the one recorded.
    public static let lead: TimeInterval = 600
    /// How long before a recording starts an event may have begun and still be the one recorded.
    public static let lateJoin: TimeInterval = 900
    /// How little of a meeting may be left at the recording's start for the next one to be the call.
    public static let wrapUp: TimeInterval = 300
    /// How long a meeting may run and still be a call rather than a block of time.
    public static let longest: TimeInterval = 4 * 3600

    /// The event recorded from `start` in the call app `bundleID`, or nil when none can be, or when two fit equally.
    public static func event(
        recordingAt start: Date, in bundleID: String, among events: [CalendarEvent]
    ) -> CalendarEvent? {
        let running = events.filter { isUnderWay($0, at: start) }
        let ranked = events.filter { event in
            canBe(event, recordingAt: start, in: bundleID)
                && !(event.start > start
                    && running.contains { $0.youAccepted || !event.youAccepted })
        }
        .map { (event: $0, rank: rank($0, recordingAt: start)) }
        .sorted { $0.rank < $1.rank }
        var seen = Set<Occurrence>()
        let distinct = ranked.filter { seen.insert(Occurrence($0.event)).inserted }
        guard let best = distinct.first else { return nil }
        if distinct.count > 1, !(best.rank < distinct[1].rank) { return nil }
        return best.event
    }

    static func isMeeting(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && !event.isCanceled && !event.isFree && !event.youDeclined
            && event.end.timeIntervalSince(event.start) < longest && event.isYours
            && (event.invitesOthers || !event.services.isEmpty)
    }

    static func canBe(
        _ event: CalendarEvent, recordingAt start: Date, in bundleID: String
    ) -> Bool {
        guard isMeeting(event), start < event.end else { return false }
        let services = event.services
        guard services.isEmpty || services.contains(where: { $0.runs(in: bundleID) }) else {
            return false
        }
        let offset = event.start.timeIntervalSince(start)
        return -lateJoin <= offset && offset <= lead
    }

    static func isUnderWay(_ event: CalendarEvent, at start: Date) -> Bool {
        isMeeting(event) && event.start <= start && event.end.timeIntervalSince(start) > wrapUp
    }

    private struct Occurrence: Hashable {
        let title: String
        let start: Date
        let end: Date

        init(_ event: CalendarEvent) {
            title = event.title
            start = event.start
            end = event.end
        }
    }

    private struct Rank: Comparable {
        let isLinked: Bool
        let isAccepted: Bool
        let distance: TimeInterval

        static func < (first: Rank, second: Rank) -> Bool {
            if first.isLinked != second.isLinked { return first.isLinked }
            if first.isAccepted != second.isAccepted { return first.isAccepted }
            return first.distance < second.distance
        }
    }

    private static func rank(_ event: CalendarEvent, recordingAt start: Date) -> Rank {
        Rank(
            isLinked: !event.services.isEmpty, isAccepted: event.youAccepted,
            distance: abs(event.start.timeIntervalSince(start)))
    }
}
