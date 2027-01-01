import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D7
@Suite struct SpeakerSortingTests {
    private func span(_ speaker: Int, _ start: Double, _ end: Double) -> SpeakerSpan {
        SpeakerSpan(start: start, end: end, speaker: speaker)
    }

    @Test func speakersAreNumberedByFirstSpeech() {
        let sorting = SpeakerSorting(
            [span(1, 5, 8), span(0, 1, 3), span(0, 9, 12.5), span(2, 11, 12), span(1, 0.5, 1)],
            centroids: [0: [1, 0], 1: [0, 1], 2: [1, 1]], until: 10)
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
        let sorting = SpeakerSorting([span(0, 0, 2)], centroids: [:], until: 5)
        #expect(sorting.spans == [SpeakerSpan(start: 0, end: 2, speaker: 0)])
        #expect(sorting.centroids == [[]])
    }

    @Test func spansAlikeButForTheirSpeakerGoInTheOrderOfUpstreamsNames() {
        let sorting = SpeakerSorting(
            [span(1, 0, 2), span(9, 0, 2)], centroids: [1: [1, 0], 9: [0, 1]], until: 5)
        #expect(sorting.centroids == [[0, 1], [1, 0]])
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
