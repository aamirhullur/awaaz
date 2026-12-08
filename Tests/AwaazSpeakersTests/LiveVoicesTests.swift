import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D22
@Suite struct LiveVoicesTests {
    static let ana: [Float] = [1, 0, 0]
    static let anaAgain: [Float] = [0.9, 0.3, 0]
    static let bo: [Float] = [0, 1, 0]
    static let cy: [Float] = [0, 0, 1]

    /// One window of four half-second frames from `offset`, each voice active over the frames given.
    static func window(
        at offset: Double, _ voices: [(embedding: [Float], frames: Range<Int>)]
    ) -> WindowAnalysis {
        let weights = (0..<4).map { frame in
            (0..<3).map { speaker -> Float in
                speaker < voices.count && voices[speaker].frames.contains(frame) ? 1 : 0
            }
        }
        return WindowAnalysis(
            SegmentationOutput(
                logProbs: [], speakerWeights: [weights], numChunks: 1, numFrames: 4,
                numSpeakers: 3, chunkOffsets: [offset], frameDuration: 0.5),
            voices.enumerated().map { speaker, voice in
                TimedEmbedding(
                    chunkIndex: 0, speakerIndex: speaker, startFrame: voice.frames.lowerBound,
                    endFrame: voice.frames.upperBound, frameWeights: [], startTime: 0, endTime: 0,
                    embedding256: voice.embedding, rho128: [])
            })
    }

    @Test func aWindowsVoiceJoinsTheVoiceItSoundsLikeOrStartsItsOwn() {
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(Self.ana, 0..<4)]))
        live.take(Self.window(at: 2, [(Self.anaAgain, 0..<2), (Self.bo, 2..<4)]))
        #expect(live.voices.count == 2)
        #expect(live.windows == 2)
        #expect(live.voice(from: 0, to: 2) == 0)
        #expect(live.voice(from: 3, to: 4) == 1)
        #expect(live.voice(from: 10, to: 12) == nil, "no voice was heard there")
    }

    @Test func aVoiceFarFromEveryVoiceStartsItsOwnAndKeepsItsNumber() {
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(Self.ana, 0..<4)]))
        live.take(Self.window(at: 2, [(Self.cy, 0..<4)]))
        live.take(Self.window(at: 4, [(Self.anaAgain, 0..<4)]))
        #expect(live.voices.count == 2, "a voice close to one heard before joins it")
        #expect(live.voice(from: 4.5, to: 5.5) == 0, "the first voice keeps number 0")
        #expect(live.voice(from: 2.5, to: 3.5) == 1)
    }

    @Test func aMomentCoveredByTwoWindowsIsSpeechOnce() {
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(Self.ana, 0..<4)]))
        live.take(Self.window(at: 1, [(Self.ana, 0..<4)]))
        #expect(live.voices.map(\.speech) == [3])
    }

    @Test func aVoiceTooShortToStartItsOwnIsLeftOut() {
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(Self.ana, 0..<4), (Self.cy, 0..<1)]))
        #expect(live.voices.count == 1, "half a second is too little to start a voice")
    }

    @Test func twoVoicesInOneWindowNeverJoinOneVoice() {
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(Self.ana, 0..<4)]))
        live.take(Self.window(at: 2, [(Self.ana, 0..<2), (Self.anaAgain, 2..<4)]))
        #expect(live.voices.count == 2, "the window heard two people, so they stay two")
    }

    @Test func whoSpokeWhenIsKeptForFiveMinutes() {
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(Self.ana, 0..<4)]))
        live.take(Self.window(at: 200, [(Self.bo, 0..<4)]))
        #expect(live.voice(from: 0, to: 2) == 0)
        live.take(Self.window(at: 400, [(Self.bo, 0..<4)]))
        #expect(live.voice(from: 0, to: 2) == nil, "five minutes on, who spoke then is let go")
        #expect(live.voice(from: 200, to: 202) == 1)
        #expect(live.voices.count == 2, "the voices themselves stay")
    }

    @Test func aVoiceLongEnoughIsNamedByTheVoiceprintItMatches() throws {
        var live = LiveVoices()
        var at = 0.0
        while at < 40 {
            live.take(Self.window(at: at, [(Self.anaAgain, 0..<4)]))
            at += 2
        }
        let voice = try #require(live.voices.first)
        #expect(voice.speech >= 30)
        let prints = [Self.bo, Self.ana]
        #expect(
            VoiceprintMatch.match(voice.embedding, speech: voice.speech, against: prints)
                == .named(1),
            "the live voice's direction is what a voiceprint is compared with")
    }
}
