import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D7
@Suite struct SpeakerSortingTests {
    private func segment(_ speaker: String, _ start: Float, _ end: Float) -> TimedSpeakerSegment {
        TimedSpeakerSegment(
            speakerId: speaker, startTimeSeconds: start, endTimeSeconds: end)
    }

    @Test func speakersAreNumberedByFirstSpeech() {
        let result = DiarizationResult(
            segments: [
                segment("S2", 5, 8), segment("S1", 1, 3), segment("S1", 9, 12.5),
                segment("S3", 11, 12), segment("S2", 0.5, 1),
            ],
            speakerDatabase: ["S1": [1, 0], "S2": [0, 1], "S3": [1, 1]])
        let sorting = SpeakerSorting(result, until: 10)
        #expect(
            sorting.spans == [
                SpeakerSpan(start: 0.5, end: 1, speaker: 0),
                SpeakerSpan(start: 1, end: 3, speaker: 1),
                SpeakerSpan(start: 5, end: 8, speaker: 0),
                SpeakerSpan(start: 9, end: 10, speaker: 1),
            ])
        #expect(sorting.speech == [3.5, 3])
        #expect(sorting.centroids == [[0, 1], [1, 0]])
        #expect(sorting.speakers == 2)
    }

    @Test func aVoiceWithoutACentroidStillCounts() {
        let sorting = SpeakerSorting(DiarizationResult(segments: [segment("S1", 0, 2)]), until: 5)
        #expect(sorting.spans == [SpeakerSpan(start: 0, end: 2, speaker: 0)])
        #expect(sorting.centroids == [[]])
    }

    static let threeVoices = SpeakerSorting(
        spans: [
            SpeakerSpan(start: 0, end: 4, speaker: 0),
            SpeakerSpan(start: 3, end: 9, speaker: 1),
            SpeakerSpan(start: 5, end: 6, speaker: 0),
            SpeakerSpan(start: 12, end: 14, speaker: 2),
            SpeakerSpan(start: 13, end: 15, speaker: 0),
        ],
        speech: [7, 6, 2], centroids: [[], [], []])

    // ADR 0016 D15
    @Test(arguments: [
        (0.0, 3.5, 0), (2.0, 9.0, 1), (3.0, 7.0, 1), (4.5, 6.0, 1), (12.0, 15.0, 0),
        (12.0, 13.5, 2),
    ])
    func aSpanGoesToTheVoiceThatCoversMostOfIt(start: Double, end: Double, speaker: Int) {
        #expect(Self.threeVoices.speaker(from: start, to: end) == speaker)
    }

    // ADR 0016 D15
    @Test(arguments: [(9.0, 12.0), (20.0, 30.0), (4.0, 4.0)])
    func aSpanNoVoiceCoversHasNoSpeaker(start: Double, end: Double) {
        #expect(Self.threeVoices.speaker(from: start, to: end) == nil)
    }
}
