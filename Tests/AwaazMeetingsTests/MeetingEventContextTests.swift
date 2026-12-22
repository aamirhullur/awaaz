import Foundation
import Testing

@testable import AwaazMeetings

// ADR 0017 D28
@Suite struct MeetingEventContextTests {
    typealias Attendee = CalendarEvent.Attendee

    static func context(_ title: String, _ attendees: [Attendee]) -> MeetingEventContext {
        let start = Date(timeIntervalSinceReferenceDate: 812_000_000)
        return MeetingEventContext(
            CalendarEvent(
                title: title, start: start, end: start, origin: .own, attendees: attendees))
    }

    @Test func peopleAreTheInviteesNamesWithoutRoomsOrGroups() {
        let context = Self.context(
            "Kestrel standup",
            [
                Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true),
                Attendee(name: "  Jonah\n Abernathy ", email: "jonah@kestrel.example"),
                Attendee(name: "Studio 4B", email: "studio4b@rooms.kestrel.example", kind: .room),
                Attendee(name: "Design list", email: "design@kestrel.example", kind: .group),
                Attendee(name: "mira castellanos", email: "mira@kestrel.example"),
            ])
        #expect(context.people == ["Mira Castellanos", "Jonah Abernathy"])
    }

    // ADR 0017 D61
    @Test func theOthersAreThePeopleComingWithoutThePersonAndWithACountOfTheUnnamed() {
        let start = Date(timeIntervalSinceReferenceDate: 812_000_000)
        let event = CalendarEvent(
            title: "Kestrel standup", start: start, end: start, origin: .own,
            attendees: [
                Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true),
                Attendee(name: "Mira", email: "Mira@kestrel.example"),
                Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example"),
                Attendee(name: "Ines Okafor", email: nil, kind: .unknown),
                Attendee(name: "jonah abernathy", email: "jonah@mailbox.example"),
                Attendee(name: nil, email: "Jonah@kestrel.example"),
                Attendee(name: nil, email: "pell@kestrel.example"),
                Attendee(name: "Pell@kestrel.example", email: "Pell@kestrel.example"),
                Attendee(name: "Studio 4B", email: "studio4b@rooms.kestrel.example", kind: .room),
                Attendee(name: "Design list", email: "design@kestrel.example", kind: .group),
                Attendee(name: "Lena Ruiz", email: "lena@kestrel.example", response: .declined),
                Attendee(name: nil, email: "wren@kestrel.example", response: .declined),
            ])
        let others = MeetingEventContext.others(in: event)
        #expect(others.names == ["Jonah Abernathy", "Ines Okafor"])
        #expect(others.unnamed == 2, "pell and the design list, each once")
        #expect(Set(others.names).isSubset(of: MeetingEventContext(event).people))
    }

    @Test(
        arguments: [
            ("tobias.ferreira-lund@kestrel.example", "Tobias Ferreira Lund"),
            ("ines_okafor@mailbox.example", "Ines Okafor"),
            ("tobias@kestrel.example", nil),
            ("t.ferreira@kestrel.example", nil),
            ("ops.team2@kestrel.example", nil),
            ("all-staff@kestrel.example", nil),
        ] as [(String, String?)])
    func anInviteeWithNoNameIsNamedFromAnEmailLikeFirstDotLast(email: String, name: String?) {
        #expect(MeetingEventContext.name(of: Attendee(name: email, email: email)) == name)
        #expect(MeetingEventContext.name(of: Attendee(name: nil, email: email)) == name)
    }

    @Test func aCompanyFromWorkMailIsKeptOnlyAsTheTitleSpellsIt() {
        let context = Self.context(
            "Orbit Labs <> Kestrel: weekly sync",
            [
                Attendee(name: "Mira Castellanos", email: "mira@kestrel.example"),
                Attendee(name: "Dev Raman", email: "dev@eng.orbitlabs.example"),
                Attendee(name: "Ines Okafor", email: "ines.okafor@mailbox.example"),
                Attendee(name: "Pell Hanley", email: "pell@pellhanley.example"),
                Attendee(name: "Studio 4B", email: "studio4b@rooms.kestrel.example", kind: .room),
            ])
        #expect(context.companies == ["Kestrel", "Orbit Labs"])
        #expect(context.title == "Orbit Labs <> Kestrel: weekly sync")
    }

    @Test(arguments: [
        ("outlook.com", true), ("yahoo.com", true), ("icloud.com", true), ("proton.me", true),
        ("yahoo.co.uk", true), ("resource.calendar.google.com", true),
        ("group.calendar.google.com", true), ("calendar.google.com", true),
        ("kestrel.example", false), ("pellhanley.co.uk", false), ("notcalendar.google.com", false),
    ])
    func freeMailAndCalendarDomainsNameNoCompany(domain: String, isPersonal: Bool) {
        #expect(MeetingEventContext.MailDomains.isPersonal(domain) == isPersonal)
    }

    @Test(
        arguments: [
            ("pellhanley.co.uk", "pellhanley"), ("eng.orbitlabs.co.uk", "orbitlabs"),
            ("eng.orbitlabs.example", "orbitlabs"), ("blue-heron.com.au", "blue-heron"),
            ("co.uk", nil), ("localhost", nil),
        ] as [(String, String?)])
    func aDomainsOrganizationIsTheLabelBeforeItsSuffix(domain: String, organization: String?) {
        #expect(MeetingEventContext.MailDomains.organization(of: domain) == organization)
    }

    @Test func aHyphenatedDomainMatchesTheTitlesWords() {
        let heron = [Attendee(name: "Ana Diaz", email: "ana@blue-heron.example")]
        #expect(Self.context("Blue Heron intro", heron).companies == ["Blue Heron"])
        #expect(Self.context("Intro", heron).companies == [])
    }

    @Test func aCompanyOnlyAnAddressNamesIsNoKnownName() {
        let context = Self.context(
            "Weekly sync", [Attendee(name: "Pat Example", email: "pat.example@orvanai.example")])
        #expect(context.companies == [])
        #expect(context.knownNames == ["Pat Example"])
    }

    @Test(arguments: [
        ("Quillon x Ardent pricing review", ["Quillon", "Ardent"]),
        ("Weekly Product Review", []),
        ("Mira / Jonah 1:1", []),
        ("Q4 Planning (Harrow Bank)", ["Harrow Bank"]),
        ("Standup", []),
        ("", []),
    ])
    func namesInTheTitleAreCompaniesUnlessThePeopleHaveThem(title: String, names: [String]) {
        let context = Self.context(
            title,
            [
                Attendee(name: "Mira Castellanos", email: "mira@mailbox.example"),
                Attendee(name: "Jonah Abernathy", email: "jonah@mailbox.example"),
            ])
        #expect(context.companies == names)
    }

    @Test func theTitleIsOneLineAndAnEmptyOneIsNone() {
        #expect(Self.context("  Kestrel\n standup  ", []).title == "Kestrel standup")
        #expect(Self.context(" \n ", []).title == nil)
    }

    @Test func knownNamesArePeopleThenCompanies() {
        let quillon = [Attendee(name: "Mira Castellanos", email: "mira@quillon.example")]
        let context = Self.context("Quillon <> Kestrel standup", quillon)
        #expect(context.knownNames == ["Mira Castellanos", "Quillon", "Kestrel"])
        #expect(Self.context("standup with quillon", quillon).companies == [])
    }

    // ADR 0017 D55
    static let zoom = "us.zoom.xos"

    static func invited(
        _ attendees: [Attendee], link: String? = "https://zoom.us/j/4155550123",
        app: String? = zoom, isBrowser: Bool = false
    ) -> String? {
        let start = Date(timeIntervalSinceReferenceDate: 812_000_000)
        return MeetingEventContext(
            CalendarEvent(
                title: "Sync", start: start, end: start, origin: .own,
                url: link.flatMap(URL.init(string:)), attendees: attendees),
            callApp: app, isBrowser: isBrowser
        ).invited
    }

    @Test func theOneOtherPersonInvitedIsTheInvitee() {
        let you = Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
        let jonah = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        let ines = Attendee(name: "Ines Okafor", email: "ines@orbitlabs.example")
        #expect(Self.invited([you, jonah]) == "Jonah Abernathy")
        #expect(Self.invited([you, jonah, ines]) == nil, "two others: no guess")
        #expect(Self.invited([you]) == nil)
        let again = Attendee(name: "mira castellanos", email: "mira@kestrel.example")
        #expect(
            Self.invited([you, jonah, again]) == "Jonah Abernathy",
            "the person listed again is still the person")
        let declined = Attendee(
            name: "Ines Okafor", email: "ines@orbitlabs.example", response: .declined)
        #expect(Self.invited([you, jonah, declined]) == "Jonah Abernathy")
        let room = Attendee(name: "Studio 4B", email: "studio4b@rooms.example", kind: .room)
        #expect(Self.invited([you, jonah, room]) == "Jonah Abernathy")
        let twice = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        #expect(Self.invited([you, jonah, twice]) == "Jonah Abernathy")
        let nameless = Attendee(name: nil, email: "ops@kestrel.example")
        #expect(
            Self.invited([you, jonah, nameless]) == nil,
            "someone with no name is still someone else")
    }

    @Test func anInviteeOfNoKnownKindOrAGroupLeavesTheCallUnnamed() {
        let you = Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
        let jonah = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        let unknown = Attendee(name: "Ines Okafor", email: "ines@orbitlabs.example", kind: .unknown)
        let group = Attendee(name: "Design list", email: "design@kestrel.example", kind: .group)
        #expect(Self.invited([you, unknown]) == nil)
        #expect(Self.invited([you, group]) == nil)
        #expect(
            Self.invited([you, jonah, unknown]) == nil, "an entry of no known kind may be a person")
        #expect(Self.invited([you, jonah, group]) == nil, "a list may bring several people")
        let declinedGroup = Attendee(
            name: "Design list", email: "design@kestrel.example", kind: .group,
            response: .declined)
        #expect(Self.invited([you, jonah, declinedGroup]) == "Jonah Abernathy")
        let list = Attendee(name: "All Staff", email: "all-staff@kestrel.example")
        #expect(Self.invited([you, list]) == nil, "a mailing list the calendar gives as a person")
        let titled = Attendee(name: "Product Design - All", email: "product@kestrel.example")
        #expect(Self.invited([you, titled]) == nil, "the word after the dash says it is a list")
    }

    static func address(on host: String) -> String { "c_1a2b3c@\(host)" }

    @Test(
        arguments: [Attendee.Kind.person, .unknown, .group],
        ["group.calendar.google.com", "Group.Calendar.Google.com"])
    func aSharedCalendarThatOrganizesItsEventsIsNobody(kind: Attendee.Kind, host: String) {
        let you = Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
        let jonah = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        let shared = Attendee(name: "Design team", email: Self.address(on: host), kind: kind)
        #expect(Self.invited([you, jonah, shared]) == "Jonah Abernathy")
        let context = Self.context("Sync", [you, jonah, shared])
        #expect(context.people == ["Mira Castellanos", "Jonah Abernathy"])
        #expect(context.invites.people.map(\.name) == ["Jonah Abernathy"])
        #expect(context.invites.isWhole)
    }

    @Test func theOwnersOwnAddressUnderAnotherNameIsTheOwnerButANamesakeIsSomeoneElse() {
        let you = Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
        let jonah = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        let alias = Attendee(name: "M. Castellanos", email: "MIRA@kestrel.example")
        #expect(Self.invited([you, jonah, alias]) == "Jonah Abernathy")
        let namesake = Attendee(name: "Mira Castellanos", email: "mira@orbitlabs.example")
        #expect(Self.invited([you, namesake]) == "Mira Castellanos")
        #expect(
            Self.invited([you, jonah, namesake]) == nil, "two other people, one named as the owner")
    }

    @Test func onlyAnEventLinkingACallTheRecordedAppCanBeNamesTheInvitee() {
        let you = Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
        let jonah = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        #expect(Self.invited([you, jonah]) == "Jonah Abernathy")
        #expect(Self.invited([you, jonah], link: nil) == nil, "no link: any huddle could match")
        #expect(Self.invited([you, jonah], app: "com.microsoft.teams2") == nil)
        #expect(Self.invited([you, jonah], app: nil) == nil)
        #expect(
            Self.invited(
                [you, jonah], link: "https://meet.google.com/abc-defg-hij",
                app: "com.google.Chrome", isBrowser: true) == "Jonah Abernathy")
        #expect(
            MeetingEventContext(
                CalendarEvent(
                    title: "Sync", start: .now, end: .now, origin: .own,
                    url: URL(string: "https://zoom.us/j/1"), attendees: [you, jonah])
            ).invited == nil, "a context read with no call app names no one")
    }
}
