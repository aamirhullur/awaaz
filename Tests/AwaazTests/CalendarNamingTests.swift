import AwaazSpeakers
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazMeetings
@testable import AwaazStore

// ADR 0017 D55
@MainActor @Suite struct CalendarNamingTests {
    static func line(
        _ id: Int64, _ start: Double, track: MeetingLineRecord.Track = .call
    )
        -> MeetingLineRecord
    {
        MeetingLineRecord(
            id: id, track: track, start: start, end: start + 2, heard: "", text: "")
    }

    static func sorting(_ speakers: [Int?], centroids: [[Float]] = []) -> SpeakerSorting {
        let voices = (speakers.compactMap { $0 }.max() ?? -1) + 1
        return SpeakerSorting(
            spans: speakers.enumerated().compactMap { index, speaker in
                speaker.map {
                    SpeakerSpan(start: Double(index) * 3, end: Double(index) * 3 + 2, speaker: $0)
                }
            },
            speech: (0..<voices).map { _ in 40 },
            centroids: (0..<voices).map { centroids.indices.contains($0) ? centroids[$0] : [] })
    }

    static func names(_ assigned: SpeakerAssignment, of lines: [MeetingLineRecord]) -> [String?] {
        let speakers = Dictionary(uniqueKeysWithValues: assigned.speakers.map { ($0.id, $0) })
        return lines.map { line in
            assigned.lines[line.id].flatMap { speakers[$0] }.map(MeetingConversation.name)
        }
    }

    @Test func theOneOtherInviteeNamesTheCallsOneVoice() {
        let lines = (0..<3).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 0, 0]), invited: "Tamsin Hale")
        #expect(assigned.speakers.map(\.name) == ["Tamsin Hale"])
        #expect(assigned.speakers.map(\.nameSource) == [.calendar])
        #expect(Self.names(assigned, of: lines) == ["Tamsin Hale", "Tamsin Hale", "Tamsin Hale"])
    }

    @Test func ofTwoVoicesTheOneWithMostLinesTakesTheNameAndTheOtherStaysNumbered() {
        let lines = (0..<4).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([1, 0, 1, 1]), invited: "Tamsin Hale")
        #expect(
            Self.names(assigned, of: lines)
                == ["Tamsin Hale", "Speaker 2", "Tamsin Hale", "Tamsin Hale"])
        #expect(assigned.speakers.map(\.nameSource) == [.calendar, nil])
    }

    @Test func aLineNoVoiceCoversIsTheInviteeToo() {
        let lines = (0..<3).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, nil, 0]), invited: "Tamsin Hale")
        #expect(Self.names(assigned, of: lines) == ["Tamsin Hale", "Tamsin Hale", "Tamsin Hale"])
        #expect(assigned.speakers.count == 1)
    }

    @Test func withNoSortingEveryCallLineIsTheInvitee() {
        let lines = [Self.line(1, 0), Self.line(2, 3, track: .you), Self.line(3, 6)]
        let assigned = SpeakerAssignment(lines, by: nil, invited: "Tamsin Hale")
        #expect(Self.names(assigned, of: lines) == ["Tamsin Hale", nil, "Tamsin Hale"])
        #expect(assigned.speakers.map(\.nameSource) == [.calendar])
    }

    @Test func aVoiceprintComesBeforeTheCalendarWhichNamesOnlyAVoiceNothingNamed() {
        let lines = (0..<3).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let print = Voiceprint(name: "Cy Lindqvist", embedding: [1, 0], speech: 60)
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 0, 1], centroids: [[1, 0], [0, 1]]),
            invited: "Tamsin Hale", voiceprints: [print])
        #expect(
            Self.names(assigned, of: lines) == ["Cy Lindqvist", "Cy Lindqvist", "Tamsin Hale"],
            "the voice with the most lines is the voiceprint's, so the invitee is the other")
        #expect(assigned.speakers.map(\.nameSource) == [.voiceprint, .calendar])
        let alone = SpeakerAssignment(
            Array(lines.prefix(2)), by: Self.sorting([0, 0], centroids: [[1, 0]]),
            invited: "Tamsin Hale", voiceprints: [print])
        #expect(alone.speakers.map(\.name) == ["Cy Lindqvist"], "no voice is left to the invitee")
    }

    @Test func aVoiceprintOfTheInviteeNamesItsVoiceAndTheCalendarNamesNoOther() {
        let lines = (0..<3).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let print = Voiceprint(name: "Tamsin Hale", embedding: [1, 0], speech: 60)
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 1, 0], centroids: [[0, 1], [1, 0]]),
            invited: "Tamsin Hale", voiceprints: [print])
        #expect(Self.names(assigned, of: lines) == ["Speaker 1", "Tamsin Hale", "Speaker 1"])
        #expect(assigned.speakers.map(\.nameSource) == [nil, .voiceprint])
    }

    static func marks(_ marks: [(String, Double)]) -> MeetMarks {
        MeetMarks(marks.map { MeetMarks.Mark(name: $0.0, start: $0.1, end: $0.1 + 2) })
    }

    @Test func meetComesBeforeAVoiceprint() {
        let lines = (0..<2).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let print = Voiceprint(name: "Cy Lindqvist", embedding: [1, 0], speech: 60)
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 0], centroids: [[1, 0]]),
            marks: Self.marks([("Odile Brun", 0), ("Odile Brun", 3)]), voiceprints: [print])
        #expect(assigned.speakers.map(\.name) == ["Odile Brun"])
        #expect(assigned.speakers.map(\.nameSource) == [.meet])
    }

    @Test func onceMeetNamesAVoiceTheCalendarNamesNoOther() {
        let lines = (0..<3).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 1, 0]),
            marks: Self.marks([("Tam Hale", 0), ("Tam Hale", 6)]), invited: "Tamsin Hale")
        #expect(
            Self.names(assigned, of: lines) == ["Tam Hale", "Speaker 2", "Tam Hale"],
            "one person is never stored as both Tam Hale and Tamsin Hale")
        #expect(assigned.speakers.map(\.nameSource) == [.meet, nil])
    }

    @Test func aLineNoVoiceCoversTakesMeetsNameBeforeTheInvitees() {
        let lines = (0..<2).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([nil, nil]), marks: Self.marks([("Tam Hale", 0)]),
            invited: "Tamsin Hale")
        #expect(Self.names(assigned, of: lines) == ["Tam Hale", nil])
        #expect(assigned.speakers.map(\.nameSource) == [.meet])
    }
}
