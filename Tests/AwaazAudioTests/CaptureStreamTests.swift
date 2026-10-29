import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct CaptureStreamTests {
    /// A 100 ms tone at `rate` starting at `start` ms of host time, silent for its first
    /// `silentMS`.
    private func buffer(
        at start: Double, rate: Double, silentMS: Double = 0
    ) throws
        -> CapturedBuffer
    {
        let frames = AVAudioFrameCount(rate / 10)
        let pcm = try #require(Sine.buffer(sampleRate: rate, frames: frames, amplitudes: [0.3]))
        if let data = pcm.floatChannelData?[0] {
            for frame in 0..<min(Int(rate * silentMS / 1000), Int(frames)) { data[frame] = 0 }
        }
        let time = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: 10 + start / 1000))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }

    private func collect(
        _ body: (CaptureStream) throws -> Void, bridged: Bool = false
    ) async rethrows -> [CapturedBuffer] {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation, bridged: bridged)
        try body(output)
        output.finish()
        var buffers: [CapturedBuffer] = []
        for await buffer in stream { buffers.append(buffer) }
        return buffers
    }

    private func expectOneTimeline(_ buffers: [CapturedBuffer]) {
        var frames: AVAudioFramePosition = 0
        for captured in buffers {
            #expect(captured.buffer.format == CaptureStream.format)
            #expect(captured.time.sampleTime == frames)
            frames += AVAudioFramePosition(captured.buffer.frameLength)
        }
    }

    private func seconds(_ buffers: [CapturedBuffer]) -> Double {
        buffers.reduce(0) { $0 + Double($1.buffer.frameLength) } / CaptureStream.format.sampleRate
    }

    @Test func everyTakeComesOutAt16kHzMonoOnOneTimeline() async throws {
        let buffers = try await collect { output in
            for index in 0..<10 {
                output.receive(try buffer(at: Double(index) * 100, rate: 48_000), from: .microphone)
            }
        }
        expectOneTimeline(buffers)
        #expect(abs(seconds(buffers) - 1) < 0.001)
    }

    /// A microphone restarted on a new rate mid-take (a headset entering its call profile)
    /// still comes out in one format, with nothing lost at the switch.
    @Test func aMicrophoneThatChangesRateMidTakeKeepsOneFormat() async throws {
        let buffers = try await collect { output in
            for index in 0..<5 {
                output.receive(try buffer(at: Double(index) * 100, rate: 48_000), from: .microphone)
            }
            for index in 5..<10 {
                output.receive(try buffer(at: Double(index) * 100, rate: 24_000), from: .microphone)
            }
        }
        expectOneTimeline(buffers)
        #expect(abs(seconds(buffers) - 1) < 0.001)
    }

    @Test func aBridgedTakeJoinsBothMicrophonesIntoOneFormat() async throws {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation, bridged: true)
        for index in 0..<12 {
            let start = Double(index) * 100
            output.receive(try buffer(at: start, rate: 48_000), from: .bridge)
            output.receive(
                try buffer(
                    at: start, rate: 24_000, silentMS: index < 4 ? 100 : index == 4 ? 60 : 0),
                from: .microphone)
        }
        output.finish()
        var buffers: [CapturedBuffer] = []
        for await buffer in stream { buffers.append(buffer) }
        expectOneTimeline(buffers)
        // The headset is real from 460 ms and has been for long enough at 1000, where the
        // bridge already was.
        #expect(abs(output.bridgedSeconds - 1) < 0.0001)
        #expect(abs(seconds(buffers) - 1.2) < 0.001)
    }

    @Test func buffersAfterTheEndAreDropped() async throws {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation)
        output.receive(try buffer(at: 0, rate: 48_000), from: .microphone)
        output.finish()
        output.receive(try buffer(at: 100, rate: 48_000), from: .microphone)
        output.finish()
        var buffers: [CapturedBuffer] = []
        for await buffer in stream { buffers.append(buffer) }
        #expect(abs(seconds(buffers) - 0.1) < 0.001)
    }
}
