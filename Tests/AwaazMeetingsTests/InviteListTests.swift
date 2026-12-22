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

    @Test func aGroupThatDeclinedLeavesTheListWhole() {
        let group = Attendee(
            name: "Design list", email: "design@kestrel.example", kind: .group,
            response: .declined)
        #expect(Self.list([Self.ines, Self.tom, group]).isWhole)
    }

    @Test func aGroupIsNobodyToName() {
        let group = Attendee(name: "Design list", email: "design@kestrel.example", kind: .group)
        #expect(Self.list([Self.tom, group]).people.map(\.name) == ["Tom Becker"])
    }
}
