import AVFAudio
import CoreAudio
import Testing

@testable import AwaazAudio

@Suite struct CycleRingTests {
    /// Writes `cycles` I/O cycles of counting samples, draining every `drainEvery`, and returns
    /// every sample read back in order.
    private func roundTrip(cycles: Int, frames: Int, channels: Int, drainEvery: Int) -> [Float] {
        let ring = CycleRing(channels: channels, maximumFrames: 2048)
        var read: [Float] = []
        var next: Float = 0
        for index in 0..<cycles {
            var samples = (0..<frames * channels).map { Float($0) + next }
            next += Float(frames * channels)
            samples.withUnsafeMutableBufferPointer { pointer in
                var list = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: UInt32(channels),
                        mDataByteSize: UInt32(pointer.count * MemoryLayout<Float>.size),
                        mData: pointer.baseAddress))
                var time = AudioTimeStamp()
                time.mSampleTime = Float64(index * frames)
                time.mFlags = .sampleTimeValid
                ring.write(&list, at: time)
            }
            if index % drainEvery == drainEvery - 1 {
                ring.drain { data, cycle in
                    read += UnsafeBufferPointer(start: data, count: cycle.frames * cycle.channels)
                }
            }
        }
        ring.drain { data, cycle in
            read += UnsafeBufferPointer(start: data, count: cycle.frames * cycle.channels)
        }
        #expect(ring.dropped == 0)
        return read
    }

    /// Far past the ring's 64 slots, every sample comes back once and in order.
    @Test func everySampleComesBackInOrderAcrossManyWraps() {
        let read = roundTrip(cycles: 1_000, frames: 480, channels: 1, drainEvery: 7)
        #expect(read.count == 480_000)
        #expect(read.enumerated().allSatisfy { Float($0.offset) == $0.element })
    }

    @Test func stereoCyclesKeepTheirChannels() {
        let read = roundTrip(cycles: 200, frames: 512, channels: 2, drainEvery: 3)
        #expect(read.count == 200 * 512 * 2)
        #expect(read.enumerated().allSatisfy { Float($0.offset) == $0.element })
    }

    /// A consumer that falls a whole ring behind loses cycles, counted, rather than reading
    /// overwritten ones.
    @Test func aConsumerTooFarBehindDropsCyclesAndSaysSo() {
        let ring = CycleRing(channels: 1, maximumFrames: 2048)
        var samples = [Float](repeating: 1, count: 480)
        for _ in 0..<70 {
            samples.withUnsafeMutableBufferPointer { pointer in
                var list = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 1, mDataByteSize: UInt32(480 * 4),
                        mData: pointer.baseAddress))
                ring.write(&list, at: AudioTimeStamp())
            }
        }
        var cycles = 0
        ring.drain { _, _ in cycles += 1 }
        #expect(cycles == 64)
        #expect(ring.dropped == 6)
    }
}
