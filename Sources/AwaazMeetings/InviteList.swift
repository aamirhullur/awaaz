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
    /// Whether `people` is everyone invited; false when the event invites a group, also one listed as a person, anyone with no name or of no known kind, or one name at two addresses.
    public let isWhole: Bool

    /// Creates a list.
    public init(you: String? = nil, people: [Person] = [], isWhole: Bool = true) {
        self.you = you
        self.people = people
        self.isWhole = isWhole
    }

    /// Reads the list from `event`, leaving out rooms and the person's own addresses, with one person for each name.
    public init(_ event: CalendarEvent) {
        let others = MeetingEventContext.others(in: event)
        let coming = others.filter { $0.response != .declined }
        let you = event.attendees.first(where: \.isYou).flatMap(MeetingEventContext.name(of:))
        var people: [Person] = []
        var seen = Set<String>()
        var names = Set([you].compactMap { $0.map(InvitedNames.whole) })
        for attendee in coming + others.filter({ $0.response == .declined }) {
            guard attendee.kind != .group, let name = MeetingEventContext.name(of: attendee),
                seen.insert(attendee.email?.lowercased() ?? name.lowercased()).inserted,
                names.insert(InvitedNames.whole(name)).inserted
            else { continue }
            people.append(Person(name: name, declined: attendee.response == .declined))
        }
        self.init(
            you: you, people: people,
            isWhole: people.count == seen.count
                && others.allSatisfy {
                    $0.kind == .person && MeetingEventContext.name(of: $0) != nil
                })
    }

    // ADR 0017 D59
    /// Whether two names are one person's, however the calendar, the call or the person writes each: Tom, Tom B, Tom A. Becker and Becker, Tom are, Tom Becker and Tom Okafor are not.
    public static func isSamePerson(_ one: String, _ other: String) -> Bool {
        one == other
            || InvitedNames.isSame(InvitedNames.parts(of: one), InvitedNames.parts(of: other))
    }
}
