import Foundation
import Testing

@testable import AwaazMeetings

// ADR 0017 D57
@Suite struct InviteListTests {
    typealias Attendee = CalendarEvent.Attendee

    static func list(_ attendees: [Attendee]) -> InviteList {
        let start = Date(timeIntervalSinceReferenceDate: 812_000_000)
        return MeetingEventContext(
            CalendarEvent(
                title: "Kestrel standup", start: start, end: start, origin: .own,
                attendees: attendees)
        ).invites
    }

    static let ines = Attendee(name: "Ines Okafor", email: "ines@kestrel.example", isYou: true)
    static let tom = Attendee(name: "Tom Becker", email: "tom@kestrel.example")

    @Test func roomsAndThePersonAreLeftOutAndADeclineIsKeptAsOne() {
        let list = Self.list([
            Self.ines, Self.tom,
            Attendee(name: "Ines at home", email: "INES@kestrel.example"),
            Attendee(name: "Studio 4B", email: "studio4b@rooms.kestrel.example", kind: .room),
            Attendee(name: "Lena Ruiz", email: "lena@kestrel.example", response: .declined),
            Attendee(name: nil, email: "raj.patel@kestrel.example", response: .unanswered),
            Attendee(name: "Tom B", email: "Tom@kestrel.example"),
        ])
        #expect(
            list
                == InviteList(
                    you: "Ines Okafor",
                    people: [
                        InviteList.Person(name: "Tom Becker"),
                        InviteList.Person(name: "Raj Patel"),
                        InviteList.Person(name: "Lena Ruiz", declined: true),
                    ]))
    }

    @Test(
        arguments: [
            Attendee(name: "Design list", email: "design@kestrel.example", kind: .group),
            Attendee(name: "Pell Hanley", email: "pell@kestrel.example", kind: .unknown),
            Attendee(name: nil, email: "jsmith@kestrel.example"),
        ])
    func aGroupOrSomeoneOfNoKnownKindOrNameLeavesTheListOpen(attendee: Attendee) {
        #expect(Self.list([Self.ines, Self.tom]).isWhole)
        #expect(!Self.list([Self.ines, Self.tom, attendee]).isWhole)
    }

    @Test func aGroupThatDeclinedLeavesTheListOpenAndAPersonWhoDidLeavesItWhole() {
        let group = Attendee(
            name: "Design list", email: "design@kestrel.example", kind: .group,
            response: .declined)
        let lena = Attendee(
            name: "Lena Ruiz", email: "lena@kestrel.example", response: .declined)
        #expect(!Self.list([Self.ines, Self.tom, group]).isWhole)
        #expect(Self.list([Self.ines, Self.tom, lena]).isWhole)
    }

    @Test func oneNameAtTwoAddressesIsOnePersonAndThePersonsOwnIsNoGuest() {
        let again = Attendee(
            name: "Becker, Tom", email: "tom@mail.example", response: .declined)
        let home = Attendee(name: "ines okafor", email: "ines@mail.example")
        let twice = Self.list([Self.ines, again, Self.tom])
        #expect(twice.people == [InviteList.Person(name: "Tom Becker")])
        #expect(!twice.isWhole, "a namesake may be on the call")
        let own = Self.list([Self.ines, Self.tom, home])
        #expect(own.people == [InviteList.Person(name: "Tom Becker")])
        #expect(!own.isWhole)
    }

    // ADR 0017 D59
    @Test(arguments: [
        ("Tom", "Tom Becker", true), ("tom becker", "Tom Becker", true),
        ("Zoe Lindqvist", "Zo\u{EB} Lindqvist", true), ("Becker, Tom", "Tom Becker", true),
        ("Becker, Tom", "Tom", true), ("Chris", "Christopher Lee", true),
        ("Chris Lee", "Christopher Lee", true), ("Dr. Tom Becker", "Tom Becker", true),
        ("Tom A. Becker", "Tom Becker", true), ("T. Becker", "Tom Becker", true),
        ("\u{1F98A}", "\u{1F98A}", true), ("Tom Becker", "Tom Okafor", false),
        ("Raj Patel", "Ravi Patel", false), ("Tommy", "Tom Becker", false),
        ("Dan", "Dana Cole", false), ("", "Tom Becker", false), ("(", "\u{1F98A}", false),
        ("Tom B", "Tom Becker", true), ("Tom B.", "Tom A. Becker", true),
        ("Maria Garcia", "Maria Garcia Lopez", true), ("Maria Garcia", "Maria Garcia-Lopez", true),
        ("Tom B", "Tom Okafor", false), ("Tom A. Becker", "Tom Archer", false),
        ("Maria Garcia Lopez", "Maria Garcia Ruiz", false),
        ("Mike Becker", "Michael Becker", false), ("Tom Becker, PhD", "Tom Becker", true),
        ("Becker, Tom, MD", "Tom Becker", true), ("Tom Becker, Jr.", "Tom", true),
        ("Rahman, Md", "Md Rahman", true), ("Tom Becker | Platform Team", "Tom Becker", true),
        ("Tom Becker - Kestrel", "Tom Archer - Kestrel", false),
        ("S\u{F8}ren Holm", "Soren Holm", true), ("\u{141}ukasz Nowak", "Lukasz Nowak", true),
        ("\u{110}or\u{111}e Nowak", "Dorde Nowak", true),
    ])
    func oneFirstNameIsThatPersonAndAnotherSurnameIsNot(
        _ one: String, _ other: String, _ same: Bool
    ) {
        #expect(InviteList.isSamePerson(one, other) == same)
        #expect(InviteList.isSamePerson(other, one) == same)
    }

    @Test(
        arguments: [
            Attendee(name: "Design list", email: "design@kestrel.example", kind: .group),
            Attendee(name: "Design Team", email: "design@kestrel.example"),
            Attendee(name: "Kestrel - Data Team", email: "data@kestrel.example"),
            Attendee(name: "Product Design - All", email: "product@kestrel.example"),
            Attendee(name: "Customer Success | Team", email: "success@kestrel.example"),
            Attendee(name: "Product Design & Research Team", email: "research@kestrel.example"),
            Attendee(name: nil, email: "all-staff@kestrel.example"),
            Attendee(name: nil, email: "all-staff@kestrel.example", kind: .unknown),
        ])
    func aGroupIsNobodyToNameAndLeavesTheListOpen(group: Attendee) {
        let list = Self.list([Self.tom, group])
        #expect(list.people.map(\.name) == ["Tom Becker"])
        #expect(!list.isWhole)
    }

    @Test(arguments: ["Lena Ruiz - Staff Engineer", "Lena Ruiz | Platform Team"])
    func aTeamInTheTitleAfterANameIsNoGroup(name: String) {
        let list = Self.list([
            Self.ines, Self.tom, Attendee(name: name, email: "lena@kestrel.example"),
        ])
        #expect(list.people.map(\.name) == ["Tom Becker", name])
        #expect(list.isWhole)
    }
}
