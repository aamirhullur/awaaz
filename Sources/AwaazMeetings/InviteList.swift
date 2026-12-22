// ADR 0017 D57
/// The people a meeting's calendar event invited besides the person: the closed list its voices can be named from; it lives in memory only.
public struct InviteList: Sendable, Equatable {
    /// Someone invited, under the name the calendar gives them.
    public struct Person: Sendable, Equatable {
        public let name: String
        public let declined: Bool

        /// Creates a person.
        public init(name: String, declined: Bool = false) {
            self.name = name
            self.declined = declined
        }
    }

    /// The name of the person whose calendar it is; nil when it gives none.
    public let you: String?
    public let people: [Person]
    /// Whether `people` is everyone invited; false when the event invites a group, or anyone with no name or of no known kind.
    public let isWhole: Bool

    /// Creates a list.
    public init(you: String? = nil, people: [Person] = [], isWhole: Bool = true) {
        self.you = you
        self.people = people
        self.isWhole = isWhole
    }

    /// Reads the list from `event`, leaving out rooms and the person's own addresses.
    public init(_ event: CalendarEvent) {
        let others = MeetingEventContext.others(in: event)
        let coming = others.filter { $0.response != .declined }
        var people: [Person] = []
        var seen = Set<String>()
        for attendee in coming + others.filter({ $0.response == .declined }) {
            guard attendee.kind != .group, let name = MeetingEventContext.name(of: attendee),
                seen.insert(attendee.email?.lowercased() ?? name.lowercased()).inserted
            else { continue }
            people.append(Person(name: name, declined: attendee.response == .declined))
        }
        self.init(
            you: event.attendees.first(where: \.isYou).flatMap(MeetingEventContext.name(of:)),
            people: people,
            isWhole: coming.allSatisfy {
                $0.kind == .person && MeetingEventContext.name(of: $0) != nil
            })
    }
}
