import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazParakeet

@Suite struct UnifiedVoiceTests {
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

    @Test func theBudgetEndsTheWaitWhileThePassRunsOn() async throws {
        let clock = TestClock()
        defer { clock.stop() }
        let slow = Task<String?, Never> {
            try? await clock.sleep(for: .seconds(2))
            return "late"
        }
        let waited = Task {
            await UnifiedRecognizer.value(of: slow, within: .milliseconds(50), clock: clock)
        }
        try #require(await eventually { clock.sleeping == 2 })
        try #require(await clock.run { clock.woken == 1 })
        #expect(await waited.value == nil)
        #expect(clock.now.offset == .milliseconds(50))
        #expect(clock.sleeping == 1, "the pass runs on")
    }

    @Test func aPassInsideTheBudgetIsUsed() async {
        let quick = Task<String?, Never> { "heard" }
        #expect(await UnifiedRecognizer.value(of: quick, within: .seconds(1)) == "heard")
    }

    // ADR 0013 D453
    @Test func aTakeWaitsTheBudgetUntilTheEvalLiftsIt() async {
        let recognizer = UnifiedRecognizer(modelsDirectory: FileManager.default.temporaryDirectory)
        #expect(UnifiedRecognizer.wholeTakeBudget == .milliseconds(1500))
        #expect(await recognizer.wholeTakeWait == .milliseconds(1500))
        await recognizer.waitForWholeTake()
        #expect(await recognizer.wholeTakeWait == nil)
        #expect(UnifiedRecognizer.budgetLeft(nil, since: .now) == nil)
    }

    // ADR 0013 D453
    @Test func withNoBudgetTheWaitLastsAsLongAsThePass() async throws {
        let clock = TestClock()
        defer { clock.stop() }
        let slow = Task<String?, Never> {
            try? await clock.sleep(for: .seconds(2))
            return "late"
        }
        let waited = Task {
            await UnifiedRecognizer.value(of: slow, within: nil, clock: clock)
        }
        try #require(await eventually { clock.sleeping == 1 })
        try #require(await clock.run { clock.woken == 1 })
        #expect(await waited.value == "late")
        #expect(clock.now.offset == .seconds(2))
    }
}
