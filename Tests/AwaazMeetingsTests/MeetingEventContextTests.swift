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
                Attendee(name: "Studio 4B", email: "c_1@resource.calendar.google.com", kind: .room),
                Attendee(name: "Design list", email: "design@kestrel.example", kind: .group),
                Attendee(name: "mira castellanos", email: "mira@kestrel.example"),
            ])
        #expect(context.people == ["Mira Castellanos", "Jonah Abernathy"])
    }

    @Test(
        arguments: [
            ("tobias.ferreira-lund@kestrel.example", "Tobias Ferreira Lund"),
            ("ines_okafor@proton.me", "Ines Okafor"),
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
                Attendee(name: "Ines Okafor", email: "ines.okafor@outlook.com"),
                Attendee(name: "Pell Hanley", email: "pell@pellhanley.co.uk"),
                Attendee(name: "Studio 4B", email: "c_1@resource.calendar.google.com", kind: .room),
            ])
        #expect(context.companies == ["Kestrel", "Orbit Labs"])
        #expect(context.title == "Orbit Labs <> Kestrel: weekly sync")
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
                Attendee(name: "Mira Castellanos", email: "mira@yahoo.com"),
                Attendee(name: "Jonah Abernathy", email: "jonah@icloud.com"),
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
}
