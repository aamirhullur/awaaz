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

    @Test(
        arguments: [
            ("tobias.ferreira-lund@kestrel.example", "Tobias Ferreira Lund"),
            ("ines_okafor@mailbox.example", "Ines Okafor"),
            ("tobias@kestrel.example", nil),
            ("t.ferreira@kestrel.example", nil),
            ("ops.team2@kestrel.example", nil),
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
    @Test func theOneOtherPersonInvitedIsTheInvitee() {
        let you = Attendee(name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
        let jonah = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        let ines = Attendee(name: "Ines Okafor", email: "ines@orbitlabs.example")
        #expect(Self.context("Sync", [you, jonah]).invited == "Jonah Abernathy")
        #expect(Self.context("Sync", [you, jonah, ines]).invited == nil, "two others: no guess")
        #expect(Self.context("Sync", [you]).invited == nil)
        let again = Attendee(name: "mira castellanos", email: "mira@kestrel.example")
        #expect(
            Self.context("Sync", [you, jonah, again]).invited == "Jonah Abernathy",
            "the person listed again is still the person")
        let declined = Attendee(
            name: "Ines Okafor", email: "ines@orbitlabs.example", response: .declined)
        #expect(Self.context("Sync", [you, jonah, declined]).invited == "Jonah Abernathy")
        let room = Attendee(name: "Studio 4B", email: "studio4b@rooms.example", kind: .room)
        #expect(Self.context("Sync", [you, jonah, room]).invited == "Jonah Abernathy")
        let twice = Attendee(name: "Jonah Abernathy", email: "jonah@kestrel.example")
        #expect(Self.context("Sync", [you, jonah, twice]).invited == "Jonah Abernathy")
        let nameless = Attendee(name: nil, email: "ops@kestrel.example")
        #expect(
            Self.context("Sync", [you, jonah, nameless]).invited == nil,
            "someone with no name is still someone else")
    }
}
