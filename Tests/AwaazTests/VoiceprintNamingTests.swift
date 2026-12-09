import AwaazSpeakers
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0016 D23
@Suite struct VoiceprintNamingTests {
    static let cy = Voiceprint(name: "Cy", embedding: [1, 0], speech: 60)

    static func voice(at distance: Double) -> [Float] {
        let cosine = 1 - distance
        return [Float(cosine), Float((1 - cosine * cosine).squareRoot())]
    }

    static func assign(_ distances: [Double]) -> SpeakerAssignment {
        let sorting = SpeakerSorting(
            spans: distances.indices.map {
                SpeakerSpan(start: Double($0) * 3, end: Double($0) * 3 + 2, speaker: $0)
            },
            speech: distances.map { _ in 40 }, centroids: distances.map(voice(at:)))
        let lines = distances.indices.map {
            MeetingLineRecord(
                id: Int64($0) + 1, track: .call, start: Double($0) * 3, end: Double($0) * 3 + 2,
                heard: "", text: "")
        }
        return SpeakerAssignment(lines, by: sorting, voiceprints: [cy])
    }

    @Test func aVoiceFarFromTheVoiceprintStaysUnnamed() {
        #expect(Self.assign([0.05]).speakers.map(\.name) == ["Cy"])
        #expect(Self.assign([0.35]).speakers.map(\.name) == [nil])
        #expect(Self.assign([0.39]).speakers.map(\.name) == [nil])
    }

    @Test func aVoiceprintNamesOnlyTheNearestOfTheVoicesNearIt() {
        let assigned = Self.assign([0.15, 0.05, 0.1])
        #expect(assigned.speakers.map(\.name) == [nil, "Cy", nil])
        #expect(assigned.speakers.map(\.nameSource) == [nil, .voiceprint, nil])
        #expect(Set(assigned.lines.values).count == 3)
    }

    @Test func aVoiceThatOwnsNoLineNeverTakesTheNameFromOneThatDoes() {
        let sorting = SpeakerSorting(
            spans: [
                SpeakerSpan(start: 0, end: 2, speaker: 0),
                SpeakerSpan(start: 10, end: 12, speaker: 1),
            ],
            speech: [40, 40], centroids: [Self.voice(at: 0.1), Self.voice(at: 0.05)])
        let line = MeetingLineRecord(id: 1, track: .call, start: 0, end: 2, heard: "", text: "")
        let assigned = SpeakerAssignment([line], by: sorting, voiceprints: [Self.cy])
        #expect(assigned.speakers.map(\.name) == ["Cy"])
        #expect(assigned.speakers.map(\.nameSource) == [.voiceprint])
    }
}
