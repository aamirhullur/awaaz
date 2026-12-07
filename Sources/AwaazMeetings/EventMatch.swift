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
        let inside = events.contains { isUnderWay($0, at: start) }
        let ranked = events.filter {
            canBe($0, recordingAt: start) && !(inside && $0.start > start)
        }
        .map { (event: $0, rank: rank($0, recordingAt: start, in: bundleID)) }
        .sorted { $0.rank < $1.rank }
        guard let best = ranked.first else { return nil }
        if ranked.count > 1, !(best.rank < ranked[1].rank) { return nil }
        return best.event
    }

    static func isMine(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && !event.isCanceled && !event.isFree && !event.youDeclined
            && event.end.timeIntervalSince(event.start) < longest && event.isYours
    }

    static func canBe(_ event: CalendarEvent, recordingAt start: Date) -> Bool {
        guard isMine(event), start < event.end else { return false }
        let offset = event.start.timeIntervalSince(start)
        return -lateJoin <= offset && offset <= lead
    }

    static func isUnderWay(_ event: CalendarEvent, at start: Date) -> Bool {
        isMine(event) && event.start <= start && event.end.timeIntervalSince(start) > wrapUp
    }

    private enum Fit: Int, Comparable {
        case runsHere
        case unlinked
        case runsElsewhere

        static func < (first: Fit, second: Fit) -> Bool { first.rawValue < second.rawValue }
    }

    private struct Rank: Comparable {
        let fit: Fit
        let distance: TimeInterval

        static func < (first: Rank, second: Rank) -> Bool {
            first.fit != second.fit ? first.fit < second.fit : first.distance < second.distance
        }
    }

    private static func rank(
        _ event: CalendarEvent, recordingAt start: Date, in bundleID: String
    ) -> Rank {
        let services = event.services
        let fit: Fit =
            services.contains { $0.runs(in: bundleID) }
            ? .runsHere : services.isEmpty ? .unlinked : .runsElsewhere
        return Rank(fit: fit, distance: abs(event.start.timeIntervalSince(start)))
    }
}
