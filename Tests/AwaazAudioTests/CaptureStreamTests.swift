import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct CaptureStreamTests {
    private func buffer(
        at start: Double, rate: Double, silentMS: Double = 0, amplitude: Float = 0.3
    ) throws
        -> CapturedBuffer
    {
        let frames = AVAudioFrameCount(rate / 10)
        let pcm = try #require(
            Sine.buffer(sampleRate: rate, frames: frames, amplitudes: [amplitude]))
        if let data = pcm.floatChannelData?[0] {
            for frame in 0..<min(Int(rate * silentMS / 1000), Int(frames)) { data[frame] = 0 }
        }
        let time = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: 10 + start / 1000))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }

    private func collect(
        _ body: (CaptureStream) throws -> Void, meetingTrack: Bool = false
    ) async rethrows -> [CapturedBuffer] {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation, meetingTrack: meetingTrack)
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

    // ADR 0003 D126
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

    @Test(arguments: [24_000.0, 48_000.0])
    func aMeetingTrackDoesNotKeepTheOldTailAfterASkip(nextRate: Double) async throws {
        let old = try buffer(at: 0, rate: 48_000, amplitude: 0.5)
        let new = try buffer(at: 200, rate: nextRate, amplitude: 0.1)
        let buffers = await collect(
            { output in
                output.receive(old, from: .microphone)
                output.receive(new, from: .microphone)
            }, meetingTrack: true)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        phrases.take(cutter.skip(from: old.time.hostTime), at: 0)
        cutter.keep(from: new.time.hostTime)
        for buffer in buffers { phrases.take(cutter.add(buffer), at: 0) }
        phrases.take(cutter.finish(), at: 0)

        let phrase = try #require(phrases.made.first)
        #expect(phrases.made.count == 1)
        #expect(phrase.startTime == new.time.hostTime)
        #expect(phrase.peak < 0.2)
        #expect(phrase.samples.count == 1_600)
    }

    @Test func aMeetingTracksResamplerOutputStaysOnTheInputClock() async throws {
        let first = try buffer(at: 0, rate: 48_000)
        let second = try buffer(at: 100, rate: 48_000)
        let buffers = await collect(
            { output in
                output.receive(first, from: .microphone)
                output.receive(second, from: .microphone)
            }, meetingTrack: true)

        try #require(buffers.count >= 2)
        #expect(buffers[0].time.hostTime == first.time.hostTime)
        #expect(buffers[1].time.hostTime == buffers[0].end)
        #expect(buffers.allSatisfy { $0.time.isHostTimeValid })
        #expect(buffers.last?.end == second.end)
    }

    @Test func aBridgedTakeJoinsBothMicrophonesIntoOneFormat() async throws {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation)
        output.move(bridged: true)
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
        #expect(abs(output.bridgedSeconds - 1) < 0.0001)
        #expect(abs(seconds(buffers) - 1.2) < 0.001)
    }

    // ADR 0003 D229
    @Test func aMoveKeepsOneTimelineAndTheSecondsBridgedBefore() async throws {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation)
        output.move(bridged: true)
        #expect(output.isBridging)
        for index in 0..<2 {
            output.receive(try buffer(at: Double(index) * 100, rate: 48_000), from: .bridge)
        }
        output.move(bridged: false)
        #expect(!output.isBridging)
        output.receive(try buffer(at: 250, rate: 44_100), from: .microphone)
        output.move(bridged: true)
        output.receive(try buffer(at: 400, rate: 48_000), from: .bridge)
        output.finish()
        #expect(output.isFinished)
        var buffers: [CapturedBuffer] = []
        for await buffer in stream { buffers.append(buffer) }
        expectOneTimeline(buffers)
        #expect(abs(output.bridgedSeconds - 0.3) < 0.0001)
        #expect(abs(seconds(buffers) - 0.4) < 0.001)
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
