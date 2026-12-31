import AwaazCore
import AwaazSpeakers
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazMeetings
@testable import AwaazStore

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

    static func sorted(
        _ said: [(MeetingLineRecord.Track, String)], voices: [Int?], invites: InviteList?,
        dictionary: [Replacement] = []
    ) async throws -> MeetingTranscript {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-talk-names-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        for rule in dictionary { try store.setReplacement(rule, at: .now) }
        let meeting = MeetingRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
            endedAt: Date(timeIntervalSinceReferenceDate: 800_000_060), appName: "Zoom",
            state: .sorting, locale: "en-US")
        try store.createMeeting(meeting)
        for (index, line) in said.enumerated() {
            try store.appendLine(
                to: meeting.id, track: line.0, start: Double(index) * 3,
                end: Double(index) * 3 + 2, heard: "", text: line.1)
        }
        await MeetingCoordinator.completeSorting(
            of: meeting.id, with: CalendarNamingTests.sorting(voices), invites: invites, in: store)
        return try #require(try store.meeting(id: meeting.id))
    }

    static let twoNames: [(MeetingLineRecord.Track, String)] = [
        (.call, "The build is green."), (.you, "Thanks, Tom. Shivon, can you go next?"),
        (.call, "Sure, support is quiet."),
    ]

    @Test func theEndSortKeepsEachClearNameWithItsVoiceAndNamesNobody() async throws {
        let transcript = try await Self.sorted(
            Self.twoNames, voices: [0, nil, 1], invites: Self.invites,
            dictionary: [Replacement(spoken: "Shivon", written: "Siobhan")])
        let said = transcript.lines[1].id
        #expect(transcript.meeting.state == .ready)
        #expect(transcript.speakers.map(\.name) == [nil, nil])
        #expect(
            transcript.speakers.map(\.clue) == [
                SpeakerClue(name: "Tom Becker", kind: .thanked, line: said, words: "Thanks, Tom"),
                SpeakerClue(
                    name: "Siobhan Keane", kind: .asked, line: said,
                    words: "Shivon, can you go next"),
            ],
            "Raj Patel was only invited, so nothing is kept of them")
        #expect(transcript.lines.map(\.speakerID).first == transcript.speakers.first?.id)
    }

    @Test func aVoiceThatMayBeEitherOfTwoPeopleKeepsNothing() async throws {
        let toms = InviteList(
            people: ["Tom Becker", "Tom Archer", "Raj Patel"].map { InviteList.Person(name: $0) })
        let lines = Self.twoNames.enumerated().map { index, said in
            Self.line(Int64(index) + 1, said.1, track: said.0)
        }
        let assigned = SpeakerAssignment(lines, by: CalendarNamingTests.sorting([0, nil, 1]))
        let first = try #require(assigned.lines[1])
        #expect(assigned.suggestedNames(in: lines, invites: toms)[first]?.count == 2)
        let transcript = try await Self.sorted(Self.twoNames, voices: [0, nil, 1], invites: toms)
        #expect(transcript.meeting.state == .ready)
        #expect(transcript.speakers.map(\.clue) == [nil, nil])
    }

    // ADR 0016 D18
    @Test func withNoEndSortTheTalkIsReadOverTheVoicesThePanelShowed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-talk-names-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let started = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let meeting = MeetingRecord(
            startedAt: started, appName: "Zoom", state: .recording, locale: "en-US")
        try store.createMeeting(meeting)
        let lines = try Self.twoNames.enumerated().map { index, line in
            try store.appendLine(
                to: meeting.id, track: line.0, start: Double(index) * 3,
                end: Double(index) * 3 + 2, heard: "", text: line.1)
        }
        let one = MeetingSpeakerRecord(label: 1)
        let two = MeetingSpeakerRecord(label: 2)
        try store.keepLiveSpeakers(
            of: meeting.id, reading: 1, speakers: [one, two],
            lines: [lines[0]: one.id, lines[2]: two.id])
        try store.endMeeting(id: meeting.id, at: started.addingTimeInterval(20), state: .sorting)
        await MeetingCoordinator.completeSorting(
            of: meeting.id, with: nil, invites: Self.invites, in: store)
        let transcript = try #require(try store.meeting(id: meeting.id))
        #expect(transcript.meeting.state == .ready)
        #expect(transcript.lines.map(\.speakerID) == [one.id, nil, two.id])
        #expect(transcript.speakers.map(\.clue?.name) == ["Tom Becker", nil])
        #expect(transcript.speakers.map(\.name) == [nil, nil])
    }

    @Test func withNoCalendarEventNothingIsKept() async throws {
        let transcript = try await Self.sorted(Self.twoNames, voices: [0, nil, 1], invites: nil)
        #expect(transcript.meeting.state == .ready)
        #expect(transcript.speakers.map(\.clue) == [nil, nil])
    }
}
