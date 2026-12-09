import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D10
@Suite struct VoiceprintMatchTests {
    private let voice: [Float] = [1, 0]

    private func voiceprint(at distance: Double) -> [Float] {
        let cosine = 1 - distance
        return [Float(cosine), Float((1 - cosine * cosine).squareRoot())]
    }

    private func match(_ distances: [Double], speech: TimeInterval = 60) -> VoiceprintMatch {
        VoiceprintMatch.match(voice, speech: speech, against: distances.map(voiceprint(at:)))
    }

    @Test func aCloseVoiceFarFromTheRestIsNamed() {
        #expect(match([0.39]) == .named(0))
        #expect(match([0.9, 0.39, 0.65]) == .named(1))
        #expect(match([0.1, 0.36]) == .named(0))
    }

    @Test func aCloseVoiceNearAnotherIsAsked() {
        #expect(match([0.39, 0.62]) == .ask(0))
        #expect(match([0.2, 0.2]) == .ask(0))
        #expect(match([0.1, 0.34]) == .ask(0))
    }

    @Test func aVoiceInTheMiddleIsAsked() {
        #expect(match([0.41]) == .ask(0))
        #expect(match([0.9, 0.64]) == .ask(1))
    }

    @Test func onlyAVoiceNearItsVoiceprintIsNamed() {
        #expect(match([0.19]) == .named(0))
        #expect(match([0.21]) != .named(0))
        #expect(match([0.35]) != .named(0))
        #expect(match([0.39]) != .named(0))
    }

    @Test func aFarVoiceIsUnknown() {
        #expect(match([0.66]) == .unknown)
        #expect(match([1.5, 0.7]) == .unknown)
        #expect(match([]) == .unknown)
    }

    @Test func aVoiceWithLittleSpeechIsNotJudged() {
        #expect(match([0.1], speech: 29.9) == .tooLittleSpeech)
        #expect(match([0.1], speech: 30) == .named(0))
    }

    @Test func aVoiceprintThatCannotBeComparedIsLeftOut() {
        let prints: [[Float]] = [[0, 0], [1, .nan], [1, 0, 0], [], voiceprint(at: 0.2)]
        #expect(VoiceprintMatch.match(voice, speech: 60, against: prints) == .named(4))
        #expect(
            VoiceprintMatch.match([0, 0], speech: 60, against: [voiceprint(at: 0.2)]) == .unknown)
    }

    @Test func distanceIsOneMinusTheCosine() throws {
        let same = try #require(VoiceprintMatch.distance([1, 2, 3], [1, 2, 3]))
        #expect(abs(same) < 1e-12)
        let scaled = try #require(VoiceprintMatch.distance([1, 2, 3], [2, 4, 6]))
        #expect(abs(scaled) < 1e-12)
        #expect(VoiceprintMatch.distance([1, 0], [0, 3]) == 1)
        #expect(VoiceprintMatch.distance([1, 0], [-2, 0]) == 2)
        let tilted = try #require(VoiceprintMatch.distance(voice, voiceprint(at: 0.4)))
        #expect(abs(tilted - 0.4) < 1e-6)
        #expect(VoiceprintMatch.distance([1, 0], [1, 0, 0]) == nil)
        #expect(VoiceprintMatch.distance([], []) == nil)
        #expect(VoiceprintMatch.distance([0, 0], [1, 0]) == nil)
        #expect(VoiceprintMatch.distance([.infinity, 0], [1, 0]) == nil)
    }
}
