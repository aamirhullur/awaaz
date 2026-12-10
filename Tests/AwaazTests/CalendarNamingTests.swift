import AwaazSpeakers
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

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

    @Test func theCalendarComesBeforeAVoiceprint() {
        let lines = (0..<2).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let print = Voiceprint(name: "Cy", embedding: [1, 0], speech: 60)
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 0], centroids: [[1, 0]]), invited: "Tamsin Hale",
            voiceprints: [print])
        #expect(assigned.speakers.map(\.name) == ["Tamsin Hale"], "the invitee, not the voiceprint")
        #expect(assigned.speakers.map(\.nameSource) == [.calendar])
    }

    @Test func aVoiceprintNeverGivesTheInviteesNameToAnotherVoice() {
        let lines = (0..<3).map { Self.line(Int64($0) + 1, Double($0) * 3) }
        let print = Voiceprint(name: "Tamsin Hale", embedding: [1, 0], speech: 60)
        let assigned = SpeakerAssignment(
            lines, by: Self.sorting([0, 1, 0], centroids: [[0, 1], [1, 0]]),
            invited: "Tamsin Hale", voiceprints: [print])
        #expect(Self.names(assigned, of: lines) == ["Tamsin Hale", "Speaker 2", "Tamsin Hale"])
    }

    @Test func theOrderOfNamesHasOneOwner() {
        #expect(SpeakerNameOrder.sources == [.person, .meet, .calendar, .voiceprint])
        #expect(
            SpeakerNameOrder.first([.voiceprint: "Cy", .calendar: "Tamsin Hale"])?.name
                == "Tamsin Hale")
        #expect(SpeakerNameOrder.first([.voiceprint: "Cy", .meet: "Odile Brun"])?.source == .meet)
        #expect(SpeakerNameOrder.first([:]) == nil)
    }
}
