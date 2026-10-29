import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct LevelBucketerTests {
    private let sineRMS = 0.5 / Float(2).squareRoot()

    @Test func a100MillisecondBufferCompletesOneBucketAndCarriesTheRest() throws {
        var bucketer = LevelBucketer()
        let buffer = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.5]))
        let first = bucketer.add(buffer)
        #expect(first.count == 1)
        #expect(abs(first[0] - sineRMS) < 0.01)
        // 4800 frames make 1.25 buckets; four buffers make exactly five.
        let rest = bucketer.add(buffer) + bucketer.add(buffer) + bucketer.add(buffer)
        #expect(rest.count == 4)
    }

    @Test func bucketsFollowTheSampleRate() throws {
        var bucketer = LevelBucketer()
        let buffer = try #require(Sine.buffer(sampleRate: 16_000, frames: 3200, amplitudes: [0.5]))
        #expect(bucketer.add(buffer).count == 2)
    }

    @Test func silenceIsZero() throws {
        var bucketer = LevelBucketer()
        let buffer = try #require(Sine.buffer(sampleRate: 48_000, frames: 7680, amplitudes: [0]))
        #expect(bucketer.add(buffer) == [0, 0])
    }

    @Test(arguments: [false, true])
    func onlyChannelZeroCounts(interleaved: Bool) throws {
        var bucketer = LevelBucketer()
        let buffer = try #require(
            Sine.buffer(
                sampleRate: 48_000, frames: 3840, amplitudes: [0.1, 0.9], interleaved: interleaved))
        let buckets = bucketer.add(buffer)
        #expect(buckets.count == 1)
        #expect(abs(buckets[0] - 0.1 / Float(2).squareRoot()) < 0.005)
    }

    @Test func aLoudBucketAfterAQuietOneReportsBothInOrder() throws {
        var bucketer = LevelBucketer()
        let quiet = try #require(Sine.buffer(sampleRate: 48_000, frames: 3840, amplitudes: [0.01]))
        let loud = try #require(Sine.buffer(sampleRate: 48_000, frames: 3840, amplitudes: [0.8]))
        let buckets = bucketer.add(quiet) + bucketer.add(loud)
        #expect(buckets.count == 2)
        #expect(buckets[0] < 0.01)
        #expect(buckets[1] > 0.5)
    }
}
