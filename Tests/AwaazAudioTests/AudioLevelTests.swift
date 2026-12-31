import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct AudioLevelTests {
    private let sineRMS = 0.5 / Float(2).squareRoot()

    @Test func sineMeasuresPeakAndRMS() throws {
        let buffer = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.5]))
        let level = AudioLevel(measuring: buffer)
        #expect(abs(level.peak - 0.5) < 0.001)
        #expect(abs(level.rms - sineRMS) < 0.005)
    }

    @Test(arguments: [false, true])
    func onlyChannelZeroCounts(interleaved: Bool) throws {
        let buffer = try #require(
            Sine.buffer(
                sampleRate: 48_000, frames: 4800, amplitudes: [0.1, 0.9], interleaved: interleaved))
        let level = AudioLevel(measuring: buffer)
        #expect(abs(level.peak - 0.1) < 0.001)
        #expect(level.rms < 0.1)
    }

    @Test func silenceSitsOnTheFloor() throws {
        let buffer = try #require(Sine.buffer(sampleRate: 48_000, frames: 480, amplitudes: [0]))
        let level = AudioLevel(measuring: buffer)
        #expect(level == .silence)
        #expect(level.decibels == AudioLevel.silenceDecibels)
    }

    @Test(arguments: zip([1, 0.1, 0.5, 0.001] as [Float], [0, -20, -6.02, -60] as [Float]))
    func decibelsFollowTwentyLogTen(amplitude: Float, expected: Float) {
        #expect(abs(AudioLevel.decibels(amplitude) - expected) < 0.05)
    }
}
