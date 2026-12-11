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

    @Test func tapBufferMeasuresTheSame() throws {
        let buffer = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.5]))
        let level = AudioLevel(measuring: AVReadOnlyAudioPCMBuffer(copying: buffer))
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
        #expect(level.normalized() == 0)
    }

    @Test(arguments: zip([1, 0.1, 0.5, 0.001] as [Float], [0, -20, -6.02, -60] as [Float]))
    func decibelsFollowTwentyLogTen(amplitude: Float, expected: Float) {
        #expect(abs(AudioLevel.decibels(amplitude) - expected) < 0.05)
    }

    @Test func normalizedSpansTheMeter() {
        #expect(AudioLevel(peak: 1, rms: 1).normalized() == 1)
        #expect(AudioLevel(peak: 0.001, rms: 0.001).normalized() == 0)
        #expect(abs(AudioLevel(peak: 0.0316, rms: 0.0316).normalized() - 0.5) < 0.01)
        #expect(AudioLevel(peak: 1, rms: 1).normalized(floor: -6) == 1)
        #expect(AudioLevel(peak: 0.5, rms: 0.5).normalized(floor: -6) == 0)
        #expect(abs(AudioLevel(peak: 0.708, rms: 0.708).normalized(floor: -6) - 0.5) < 0.01)
    }
}
