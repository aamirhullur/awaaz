import AwaazCore
import AwaazMeetings
import AwaazSpeakers
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0017 D72
@MainActor @Suite struct TalkNamingTests {
    static let invites = InviteList(
        you: "Ines Okafor",
        people: [
            InviteList.Person(name: "Tom Becker"), InviteList.Person(name: "Siobhan Keane"),
            InviteList.Person(name: "Raj Patel"),
        ])

    static func line(
        _ id: Int64, _ text: String, track: MeetingLineRecord.Track = .call
    ) -> MeetingLineRecord {
        MeetingLineRecord(
            id: id, track: track, start: Double(id - 1) * 3, end: Double(id - 1) * 3 + 2,
            heard: "", text: text)
    }

    @Test func theSortedVoicesTakeTheNamesTheTalkGivesThem() throws {
        let lines = [
            Self.line(1, "The build is green."),
            Self.line(2, "Thanks, Tom. Shivon, can you go next?", track: .you),
            Self.line(3, "Sure, support is quiet."),
        ]
        let assigned = SpeakerAssignment(lines, by: CalendarNamingTests.sorting([0, nil, 1]))
        let offered = assigned.suggestedNames(
            in: lines, invites: Self.invites,
            dictionary: [Replacement(spoken: "Shivon", written: "Siobhan")])
        let first = try #require(assigned.lines[1])
        let second = try #require(assigned.lines[3])
        #expect(offered[first]?.map(\.name) == ["Tom Becker"])
        #expect(offered[first]?.map(\.clue.line) == [2])
        #expect(offered[first]?.map(\.clue.speaker) == [.you])
        #expect(offered[second]?.map(\.name) == ["Siobhan Keane"])
    }

    @Test func aNameAVoiceAlreadyHasIsOfferedToNoOther() throws {
        let lines = [
            Self.line(1, "The build is green."),
            Self.line(2, "Thanks, Tom.", track: .you),
            Self.line(3, "Support is quiet."),
        ]
        let print = Voiceprint(name: "Tom Becker", embedding: [0, 1], speech: 60)
        let assigned = SpeakerAssignment(
            lines, by: CalendarNamingTests.sorting([0, nil, 1], centroids: [[1, 0], [0, 1]]),
            voiceprints: [print])
        #expect(assigned.speakers.map(\.name) == [nil, "Tom Becker"])
        #expect(assigned.suggestedNames(in: lines, invites: Self.invites).isEmpty)
    }

    @Test func aCallLineNoVoiceCoversIsNoVoicesTurn() {
        let lines = [
            Self.line(1, "The build is green."), Self.line(2, "Mine too."),
            Self.line(3, "Thanks, Tom.", track: .you),
        ]
        let assigned = SpeakerAssignment(lines, by: CalendarNamingTests.sorting([0, nil, nil]))
        #expect(assigned.lines[2] == nil)
        #expect(assigned.suggestedNames(in: lines, invites: Self.invites).isEmpty)
    }
}
