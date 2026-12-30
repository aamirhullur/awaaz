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
    /// How far apart two starts may be and still count as equally near the recording.
    public static let sameStart: TimeInterval = 120
    // ADR 0017 D54
    /// How long after a call is asked about an event may begin and still name the ask.
    public static let askLead: TimeInterval = 120

    /// The event recorded from `start` in the call app `bundleID`, a browser when `isBrowser` says so, or any app when `bundleID` is nil, starting at most `lead` after it; nil when none can be or it is not clear which one is.
    public static func event(
        recordingAt start: Date, in bundleID: String?, isBrowser: Bool,
        among events: [CalendarEvent],
        lead: TimeInterval = EventMatch.lead
    ) -> CalendarEvent? {
        let kept = Self.kept(events)
        let running = kept.map(\.event).filter { isUnderWay($0, at: start) }
        var ranked: [(key: Occurrence, event: CalendarEvent, rank: Rank)] = []
        for (key, event) in kept
        where canBe(event, recordingAt: start, in: bundleID, isBrowser: isBrowser, lead: lead) {
            let rank = rank(event, recordingAt: start)
            let hiding = running.filter {
                event.start > start && ($0.youAccepted || !event.youAccepted)
            }
            if hiding.contains(where: {
                rank.distance < start.timeIntervalSince($0.start)
                    || event.start.timeIntervalSince($0.start) <= sameStart
            }) {
                return nil
            }
            if hiding.isEmpty { ranked.append((key, event, rank)) }
        }
        ranked.sort { $0.rank < $1.rank }
        var seen = Set<Occurrence>()
        let distinct = ranked.filter { seen.insert($0.key).inserted }
        guard let best = distinct.first else { return nil }
        if distinct.count > 1, best.rank.ties(distinct[1].rank) { return nil }
        return best.event
    }

    // ADR 0017 D54
    /// The event a call asked about at `now` in the app `bundleID` is: one under way or starting at most `askLead` after, that carries a link to a call the app runs.
    public static func askedEvent(
        at now: Date, in bundleID: String, isBrowser: Bool, among events: [CalendarEvent]
    ) -> CalendarEvent? {
        event(
            recordingAt: now, in: bundleID, isBrowser: isBrowser,
            among: events.filter { !$0.services.isEmpty }, lead: askLead)
    }

    // ADR 0017 D61
    /// The events starting before `end` that a call recorded from their start, or from `now` when they have begun, would be named from in whatever app it is held, soonest first.
    public static func meetings(
        from now: Date, until end: Date, among events: [CalendarEvent]
    ) -> [CalendarEvent] {
        let ordered = events.filter { isMeeting($0) || $0.isCanceled || $0.youDeclined }
            .sorted { $0.start < $1.start }
        return ordered.filter { event in
            guard event.start < end, isMeeting(event) else { return false }
            let start = max(now, event.start)
            let around = ordered.filter {
                $0.start <= start.addingTimeInterval(lead) && start < $0.end
            }
            return self.event(recordingAt: start, in: nil, isBrowser: false, among: around)
                == event
        }
    }

    // ADR 0017 D61
    /// The meetings starting before `end` that a call recorded at `now` or later can be, also when another at the same time leaves it unclear which one the call is.
    public static func ahead(
        from now: Date, until end: Date, among events: [CalendarEvent]
    ) -> [CalendarEvent] {
        kept(events).map(\.event).filter { event in
            event.start < end
                && canBe(event, recordingAt: max(now, event.start), in: nil, isBrowser: false)
        }
    }

    private static func kept(
        _ events: [CalendarEvent]
    ) -> [(key: Occurrence, event: CalendarEvent)] {
        let copies = events.enumerated().map { (key: Occurrence($1, at: $0), event: $1) }
        let ruledOut = Set(
            copies.filter { $0.event.isCanceled || $0.event.youDeclined }.map(\.key))
        return copies.filter { !ruledOut.contains($0.key) }
    }

    static func isMeeting(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && !event.isCanceled && !event.isFree && !event.youDeclined
            && event.end.timeIntervalSince(event.start) < longest && event.isYours
            && (event.invitesOthers || !event.services.isEmpty)
    }

    static func canBe(
        _ event: CalendarEvent, recordingAt start: Date, in bundleID: String?, isBrowser: Bool,
        lead: TimeInterval = EventMatch.lead
    ) -> Bool {
        guard isMeeting(event), start < event.end else { return false }
        let services = event.services
        // ADR 0017 D50
        let runs = { (service: CallApps.Service) in
            bundleID.map { service.runs(in: $0, isBrowser: isBrowser) } ?? true
        }
        guard services.isEmpty || services.contains(where: runs) else { return false }
        let offset = event.start.timeIntervalSince(start)
        return -lateJoin <= offset && offset <= lead
    }

    static func isUnderWay(_ event: CalendarEvent, at start: Date) -> Bool {
        isMeeting(event) && event.start <= start && event.end.timeIntervalSince(start) > wrapUp
    }

    private enum Occurrence: Hashable {
        case shared(String, Date)
        case alone(Int)

        init(_ event: CalendarEvent, at index: Int) {
            self = event.externalID.map { .shared($0, event.start) } ?? .alone(index)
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

        func ties(_ other: Rank) -> Bool {
            isLinked == other.isLinked && isAccepted == other.isAccepted
                && abs(distance - other.distance) <= EventMatch.sameStart
        }
    }

    private static func rank(_ event: CalendarEvent, recordingAt start: Date) -> Rank {
        Rank(
            isLinked: !event.services.isEmpty, isAccepted: event.youAccepted,
            distance: abs(event.start.timeIntervalSince(start)))
    }
}
