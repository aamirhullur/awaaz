import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D10
// ADR 0016 D23
@Suite struct VoiceprintMatchTests {
    private let voice: [Float] = [1, 0]

    private func voiceprint(at distance: Double) -> [Float] {
        let cosine = 1 - distance
        return [Float(cosine), Float((1 - cosine * cosine).squareRoot())]
    }

    private func match(_ distances: [Double], speech: TimeInterval = 60) -> VoiceprintMatch {
        VoiceprintMatch.match(voice, speech: speech, against: distances.map(voiceprint(at:)))
    }

    private func asks(
        _ found: VoiceprintMatch, about index: Int = 0, at distance: Double
    ) -> Bool {
        guard case .ask(let asked, let apart) = found else { return false }
        return asked == index && abs(apart - distance) < 1e-6
    }

    private func call(_ distances: [Double], taken: Set<Int> = []) -> [VoiceprintMatch] {
        VoiceprintMatch.match(
            distances.map { (voice: voiceprint(at: $0), speech: 60) }, against: [voice],
            taken: taken)
    }

    @Test func aCloseVoiceFarFromTheRestIsNamed() {
        #expect(match([0.19]) == .named(0))
        #expect(match([0.9, 0.19, 0.65]) == .named(1))
        #expect(match([0.05, 0.31]) == .named(0))
    }

    @Test func aCloseVoiceNearAnotherIsAsked() {
        #expect(asks(match([0.19, 0.42]), at: 0.19))
        #expect(asks(match([0.1, 0.1]), at: 0.1))
        #expect(asks(match([0.05, 0.28]), at: 0.05))
    }

    @Test func aVoiceInTheMiddleIsAsked() {
        #expect(asks(match([0.41]), at: 0.41))
        #expect(asks(match([0.9, 0.64]), about: 1, at: 0.64))
    }

    @Test func onlyAVoiceNearItsVoiceprintIsNamed() {
        #expect(match([0.19]) == .named(0))
        #expect(match([0.21]) != .named(0))
        #expect(match([0.35]) != .named(0))
        #expect(match([0.39]) != .named(0))
        #expect(asks(match([0.21]), at: 0.21))
        #expect(asks(match([0.35]), at: 0.35))
        #expect(asks(match([0.39]), at: 0.39))
    }

    @Test func aVoiceprintNamesOnlyTheNearestVoiceOfACall() {
        let found = call([0.15, 0.05, 0.5, 0.1])
        #expect(found[1] == .named(0))
        #expect(asks(found[0], at: 0.15))
        #expect(asks(found[2], at: 0.5))
        #expect(asks(found[3], at: 0.1))
    }

    @Test func ofTwoVoicesAsNearTheFirstToSpeakIsNamed() {
        let found = call([0.1, 0.1])
        #expect(found[0] == .named(0))
        #expect(asks(found[1], at: 0.1))
    }

    @Test func aVoiceprintWhoseNameTheCallHasNamesNoVoice() {
        let found = call([0.05, 0.3], taken: [0])
        #expect(asks(found[0], at: 0.05))
        #expect(asks(found[1], at: 0.3))
    }

    @Test func eachVoiceprintNamesItsOwnNearestVoice() {
        let ana = voiceprint(at: 0.05)
        let bo = [ana[1], ana[0]]
        let found = VoiceprintMatch.match(
            [
                (voice: bo, speech: 60), (voice: ana, speech: 60),
                (voice: voiceprint(at: 0.01), speech: 10),
            ],
            against: [[1, 0], [0, 1]])
        #expect(found == [.named(1), .named(0), .tooLittleSpeech])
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
        let prints: [[Float]] = [[0, 0], [1, .nan], [1, 0, 0], [], voiceprint(at: 0.1)]
        #expect(VoiceprintMatch.match(voice, speech: 60, against: prints) == .named(4))
        #expect(
            VoiceprintMatch.match([0, 0], speech: 60, against: [voiceprint(at: 0.1)]) == .unknown)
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
