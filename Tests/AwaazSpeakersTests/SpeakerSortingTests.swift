import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D7
@Suite struct SpeakerSortingTests {
    private func segment(_ speaker: String, _ start: Float, _ end: Float) -> TimedSpeakerSegment {
        TimedSpeakerSegment(
            speakerId: speaker, embedding: [], startTimeSeconds: start, endTimeSeconds: end,
            qualityScore: 1)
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

    @Test func noSpeechSortsNoVoices() {
        let sorting = SpeakerSorting(DiarizationResult(segments: [segment("S1", 4, 6)]), until: 3)
        #expect(sorting == SpeakerSorting(spans: [], speech: [], centroids: []))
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

// ADR 0016 D3
@Suite struct FindingsTests {
    private func embedding(chunk: Int, speaker: Int) -> TimedEmbedding {
        TimedEmbedding(
            chunkIndex: chunk, speakerIndex: speaker, startFrame: 0, endFrame: 2,
            frameWeights: [1, 1], startTime: 0, endTime: 1, embedding256: [Float(chunk)],
            rho128: [Double(speaker)])
    }

    private func analysis(
        _ weights: [[[Float]]], offsets: [Double], speakers: [Int]
    ) -> WindowAnalysis {
        WindowAnalysis(
            SegmentationOutput(
                logProbs: [], speakerWeights: weights, numChunks: weights.count, numFrames: 2,
                numSpeakers: 3, chunkOffsets: offsets, frameDuration: 0.5),
            speakers.enumerated().map { embedding(chunk: $0.offset, speaker: $0.element) })
    }

    @Test func windowsKeepTheirPlaceAcrossCalls() {
        var findings = Findings()
        findings.keep(analysis([[[1, 0, 0], [0.9, 0.6, 0]]], offsets: [0], speakers: [0]))
        findings.keep(
            analysis(
                [[[0, 0, 0], [0, 0, 0]], [[0.2, 0, 1], [0, 0.51, 0]]], offsets: [4, 8],
                speakers: [2, 1]))
        #expect(findings.windows == 3)
        #expect(findings.masks == [[0b001, 0b011], [0, 0], [0b100, 0b010]])
        #expect(findings.embeddings.map(\.chunkIndex) == [0, 1, 2])
        #expect(findings.embeddings.map(\.speakerIndex) == [0, 2, 1])
        #expect(findings.embeddings.allSatisfy { $0.frameWeights.isEmpty })
        let prepared = findings.prepared
        #expect(
            prepared.segmentation.speakerWeights == [
                [[1, 0, 0], [1, 1, 0]], [[0, 0, 0], [0, 0, 0]], [[0, 0, 1], [0, 1, 0]],
            ])
        #expect(prepared.segmentation.chunkOffsets == [0, 4, 8])
        #expect(prepared.segmentation.numChunks == 3)
        #expect(prepared.segmentation.numFrames == 2)
        #expect(prepared.segmentation.numSpeakers == 3)
        #expect(prepared.segmentation.frameDuration == 0.5)
        #expect(prepared.timedEmbeddings.count == 3)
    }
}
