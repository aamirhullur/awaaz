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
}
