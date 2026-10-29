import Foundation
import Testing

@testable import AwaazParakeet

@Suite struct UnifiedVoiceTests {
    /// A 200 Hz tone of `seconds` whose RMS is `decibels` dBFS, after `lead` seconds of quiet.
    private func tone(_ decibels: Float, seconds: Double = 0.4, lead: Double = 0.3) -> [Float] {
        let rate = 16_000.0
        let amplitude = powf(10, decibels / 20) * Float(2).squareRoot()
        let quiet = [Float](repeating: 0.000_1, count: Int(lead * rate))
        let voice = (0..<Int(seconds * rate)).map {
            amplitude * Float(sin(2 * Double.pi * 200 * Double($0) / rate))
        }
        return quiet + voice + quiet
    }

    @Test func aTapOrAWhisperIsFaint() {
        #expect(UnifiedRecognizer.voice(in: tone(-60)) == .faint)
        #expect(UnifiedRecognizer.voice(in: tone(-47)) == .faint)
        #expect(UnifiedRecognizer.voice(in: []) == .faint)
    }

    @Test func aQuietTakeIsUnsure() {
        #expect(UnifiedRecognizer.voice(in: tone(-43)) == .unsure)
    }

    @Test func aShortWordAtSpeakingLevelHoldsAVoice() {
        #expect(UnifiedRecognizer.voice(in: tone(-30, seconds: 0.25)) == .clear)
    }

    @Test func theBudgetEndsTheWaitWhileThePassRunsOn() async {
        let slow = Task<String?, Never> {
            try? await Task.sleep(for: .seconds(2))
            return "late"
        }
        let started = ContinuousClock.now
        let value = await UnifiedRecognizer.value(of: slow, within: .milliseconds(50))
        #expect(value == nil)
        #expect(ContinuousClock.now - started < .milliseconds(500))
        slow.cancel()
    }

    @Test func aPassInsideTheBudgetIsUsed() async {
        let quick = Task<String?, Never> { "heard" }
        #expect(await UnifiedRecognizer.value(of: quick, within: .seconds(1)) == "heard")
    }
}
