import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct ChunkAssemblerTests {
    private static let rate: Double = 48_000

    private func cycle(frames: Int, channels: Int, first: Int) -> [Float] {
        (0..<frames * channels).map { Float(first * channels + $0) }
    }

    private func append(
        _ assembler: inout ChunkAssembler, frames: Int = 480, channels: Int = 1,
        sampleTime: Float64, hostTime: UInt64? = nil
    ) -> [ChunkAssembler.Chunk] {
        let samples = cycle(frames: frames, channels: channels, first: Int(sampleTime))
        return samples.withUnsafeBufferPointer {
            assembler.append(
                $0.baseAddress!, frames: frames, channels: channels, sampleTime: sampleTime,
                hostTime: hostTime)
        }
    }

    @Test func tenMillisecondCyclesBecomeTwentyMillisecondBuffers() throws {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        var assembler = ChunkAssembler(format: format)
        var chunks: [ChunkAssembler.Chunk] = []
        for index in 0..<5 {
            chunks += append(&assembler, sampleTime: Float64(index * 480))
        }
        #expect(chunks.count == 2)
        #expect(chunks.allSatisfy { $0.buffer.frameLength == 960 })
        let second = try #require(chunks.last?.buffer.floatChannelData?[0])
        #expect(second[0] == 960)
        #expect(second[959] == 1919)
        let rest = assembler.take()
        #expect(rest?.buffer.frameLength == 480)
        let none = assembler.take()
        #expect(none == nil)
    }

    // ADR 0003 D127
    @Test(arguments: [false, true])
    func aBufferStartingMidCycleIsStampedAtItsFirstFrame(splitOnHostClockBreak: Bool) throws {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        var assembler = ChunkAssembler(format: format, splitOnHostClockBreak: splitOnHostClockBreak)
        let origin = AVAudioTime.hostTime(forSeconds: 100)
        var chunks: [ChunkAssembler.Chunk] = []
        for index in 0..<3 {
            let start = index * 700
            chunks += append(
                &assembler, frames: 700, sampleTime: Float64(start),
                hostTime: origin + AVAudioTime.hostTime(forSeconds: Double(start) / Self.rate))
        }
        #expect(chunks.count == 2)
        let second = try #require(chunks.last?.hostTime)
        let seconds = AVAudioTime.seconds(forHostTime: second - origin)
        #expect(abs(seconds - 0.02) < 0.00001)
    }

    @Test func aSkippedCycleEndsTheBufferFillingSoItNeverSpansTheGap() throws {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        var assembler = ChunkAssembler(format: format)
        var chunks = append(&assembler, frames: 240, sampleTime: 0)
        chunks += append(&assembler, frames: 240, sampleTime: 240)
        chunks += append(&assembler, frames: 240, sampleTime: 720)
        #expect(chunks.count == 1)
        #expect(chunks.first?.buffer.frameLength == 480)
        let rest = assembler.take()
        #expect(rest?.buffer.frameLength == 240)
    }

    @Test(arguments: [(0.0, nil), (nil, 0.01), (0.01, 0.0), (0.0, 0.03)] as [(Double?, Double?)])
    func aMeetingChunkEndsAtAHostClockBreak(first: Double?, second: Double?) throws {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        var assembler = ChunkAssembler(format: format, splitOnHostClockBreak: true)
        let firstTime = first.map { AVAudioTime.hostTime(forSeconds: 100 + $0) }
        let secondTime = second.map { AVAudioTime.hostTime(forSeconds: 100 + $0) }
        #expect(append(&assembler, sampleTime: 0, hostTime: firstTime).isEmpty)

        let completed = append(&assembler, sampleTime: 480, hostTime: secondTime)

        #expect(completed.count == 1)
        let earlier = try #require(completed.first)
        #expect(earlier.buffer.frameLength == 480)
        #expect(earlier.hostTime == firstTime)
        let remainder = assembler.take()
        let later = try #require(remainder)
        #expect(later.buffer.frameLength == 480)
        #expect(later.hostTime == secondTime)
    }

    @Test func interleavedStereoIsDeinterleaved() throws {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 2))
        var assembler = ChunkAssembler(format: format)
        _ = append(&assembler, frames: 4, channels: 2, sampleTime: 0)
        let taken = assembler.take()
        let chunk = try #require(taken)
        let data = try #require(chunk.buffer.floatChannelData)
        #expect((0..<4).map { data[0][$0] } == [0, 2, 4, 6])
        #expect((0..<4).map { data[1][$0] } == [1, 3, 5, 7])
    }
}
