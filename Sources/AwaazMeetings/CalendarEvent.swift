import Foundation

/// One event from the person's calendar, as a meeting is matched to it; it lives in memory only.
public struct CalendarEvent: Sendable, Equatable {
    /// Someone or something invited to the event.
    public struct Attendee: Sendable, Equatable {
        /// What an invitee is; only people have names worth hearing.
        public enum Kind: Sendable {
            case person
            // ADR 0017 D55
            /// A room or a thing booked, or a shared calendar, which Google names as the organizer of the events on it.
            case room
            case group
            // ADR 0017 D55
            /// An invitee the calendar does not say the kind of.
            case unknown
        }

        /// What an invitee answered the invite with.
        public enum Response: Sendable {
            case accepted
            case tentative
            case unanswered
            case declined
        }

        public let name: String?
        public let email: String?
        public let kind: Kind
        /// The person whose calendar it is.
        public let isYou: Bool
        public let response: Response

        // ADR 0017 D55
        /// Creates an attendee; an address of a calendar rather than a person makes it a room, whatever `kind` says.
        public init(
            name: String?, email: String?, kind: Kind = .person, isYou: Bool = false,
            response: Response = .accepted
        ) {
            self.name = name
            self.email = email
            self.kind = MeetingEventContext.MailDomains.isCalendar(address: email) ? .room : kind
            self.isYou = isYou
            self.response = response
        }
    }

    /// The calendar an event is on, as far as it says whose the event is.
    public struct Origin: Sendable, Equatable {
        /// Subscribed to, or the built-in birthdays: nobody's own events.
        public let isSubscribed: Bool
        public let allowsChanges: Bool
        /// The calendar the person's new events go to.
        public let isDefault: Bool
        /// Kept only on this Mac.
        public let isLocal: Bool

        /// Creates an origin.
        public init(
            isSubscribed: Bool = false, allowsChanges: Bool = true, isDefault: Bool = false,
            isLocal: Bool = false
        ) {
            self.isSubscribed = isSubscribed
            self.allowsChanges = allowsChanges
            self.isDefault = isDefault
            self.isLocal = isLocal
        }

        /// The calendar the person's new events go to.
        public static let own = Origin(isDefault: true)

        // ADR 0017 D60
        /// Whether an event on it can name a call: the person can change it, and it is not subscribed to.
        public var canNameCalls: Bool { !isSubscribed && allowsChanges }
    }

    public let title: String
    public let start: Date
    public let end: Date
    public let origin: Origin
    public let isAllDay: Bool
    public let isCanceled: Bool
    /// Whether it leaves the person free, as a hold or a lunch does.
    public let isFree: Bool
    public let location: String?
    public let url: URL?
    /// The description, where calendars put the call's link.
    public let notes: String?
    public let attendees: [Attendee]
    /// The calendar server's identifier for the event: the same in each calendar that shows it, and in every occurrence of a repeating one.
    public let externalID: String?
    // ADR 0017 D60
    /// The identifier of the calendar it is on, as the person's off switches keep it.
    public let calendarID: String?
    // ADR 0017 D61
    /// The call services its link or location names.
    public let services: Set<CallService>

    /// Creates an event.
    public init(
        title: String, start: Date, end: Date, origin: Origin, isAllDay: Bool = false,
        isCanceled: Bool = false, isFree: Bool = false, location: String? = nil, url: URL? = nil,
        notes: String? = nil, attendees: [Attendee] = [], externalID: String? = nil,
        calendarID: String? = nil
    ) {
        self.title = title
        self.start = start
        self.end = end
        self.origin = origin
        self.isAllDay = isAllDay
        self.isCanceled = isCanceled
        self.isFree = isFree
        self.location = location
        self.url = url
        self.notes = notes
        self.attendees = attendees
        self.externalID = externalID
        self.calendarID = calendarID
        services = [location, url?.absoluteString, notes].compactMap(\.self).reduce(
            CallService.placed(in: location ?? "")
        ) { $0.union(CallService.linked(in: $1)) }
    }

    // ADR 0017 D60
    /// Whether the calendar it is on is one of those the person turned `off`.
    public func isOff(_ off: Set<String>) -> Bool { calendarID.map { off.contains($0) } ?? false }

    /// Whether the person said no to it.
    public var youDeclined: Bool { attendees.contains { $0.isYou && $0.response == .declined } }

    /// Whether the person said yes, or it lists them with nothing to answer, as their own block does.
    public var youAccepted: Bool { !attendees.contains { $0.isYou && $0.response != .accepted } }

    // ADR 0017 D26
    /// Whether it is the person's own: on a calendar they can change, it lists them as an invitee or the organizer, or lists no one on their default calendar or one on this Mac.
    public var isYours: Bool {
        guard origin.canNameCalls else { return false }
        if attendees.contains(where: \.isYou) { return true }
        return attendees.isEmpty && (origin.isDefault || origin.isLocal)
    }

    /// Whether it invites anyone besides the person; a room booked is no one.
    public var invitesOthers: Bool { attendees.contains { !$0.isYou && $0.kind != .room } }

    /// The invited people, without rooms or groups; an invitee of no known kind counts as one.
    public var people: [Attendee] { attendees.filter { $0.kind == .person || $0.kind == .unknown } }

    // ADR 0017 D55
    var guests: [Attendee] {
        let yours = Set(attendees.filter(\.isYou).compactMap { $0.email?.lowercased() })
        return attendees.filter { attendee in
            attendee.kind != .room && !attendee.isYou
                && (attendee.email.map { !yours.contains($0.lowercased()) } ?? true)
        }
    }
}
