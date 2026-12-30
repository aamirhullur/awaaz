import AVFAudio
import Synchronization
import os

// ADR 0003 D163
/// The one way a take's audio leaves capture: as `format`, on one continuous timeline, whatever microphone it came from.
public final class CaptureStream: Sendable {
    /// What every buffer out is: Float32, deinterleaved, mono, 16 kHz.
    public static let format: AVAudioFormat = {
        guard
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: FormatConverter.sampleRate,
                channels: 1, interleaved: false)
        else { preconditionFailure("16 kHz mono Float32 is a valid format") }
        return format
    }()

    enum Source: Sendable {
        case microphone
        // ADR 0003 D38
        case bridge
    }

    private struct TrackClock {
        let firstOutputFrame: AVAudioFramePosition
        let inputRate: Double
        var inputFrames: AVAudioFramePosition = 0
        var inputEnd: UInt64 = 0

        func hasGap(before start: UInt64) -> Bool {
            let frame = AVAudioTime.hostTime(
                forSeconds: 1 / min(inputRate, CaptureStream.format.sampleRate))
            return max(start, inputEnd) - min(start, inputEnd) > frame
        }

        func time(at outputFrame: AVAudioFramePosition) -> AVAudioTime {
            let input = AVAudioTime.hostTime(forSeconds: Double(inputFrames) / inputRate)
            let output = AVAudioTime.hostTime(
                forSeconds: Double(outputFrame - firstOutputFrame) / CaptureStream.format.sampleRate
            )
            let host =
                if input >= output {
                    inputEnd - min(inputEnd, input - output)
                } else {
                    inputEnd + (output - input)
                }
            return AVAudioTime(hostTime: host)
        }
    }

    // ADR 0003 D234
    private struct Silence {
        var cause: Interruption
        let since: UInt64

        func unheard(until end: UInt64) -> Duration {
            let gap = AVAudioTime.seconds(forHostTime: end - min(end, since))
            return cause.unheard(in: .seconds(gap))
        }
    }

    private struct State {
        var handover: BridgeHandover?
        var bridgedBefore: Double = 0
        var converters: [Source: FormatConverter] = [:]
        var trackClocks: [Source: TrackClock] = [:]
        var sentFrames: AVAudioFramePosition = 0
        // ADR 0003 D39
        var sentThrough: UInt64 = 0
        // ADR 0003 D40
        var voiceThrough: UInt64 = 0
        var noise = NoiseFloor()
        var silence: Silence?
        // ADR 0003 D235
        var missed: Duration = .zero
        var isFinished = false
        var outbox: [CapturedBuffer] = []
    }

    private let state = Mutex(State())
    // ADR 0003 D41
    private let delivering = Mutex(())
    private let continuation: AsyncStream<CapturedBuffer>.Continuation
    private let meetingTrack: Bool
    // ADR 0003 D42
    private let bridgeEnded: @Sendable () -> Void

    init(
        into continuation: AsyncStream<CapturedBuffer>.Continuation, meetingTrack: Bool = false,
        bridgeEnded: @escaping @Sendable () -> Void = {}
    ) {
        self.continuation = continuation
        self.meetingTrack = meetingTrack
        self.bridgeEnded = bridgeEnded
    }

    // ADR 0003 D228
    var isBridging: Bool {
        state.withLock { $0.handover.map { !$0.isLive } ?? false }
    }

    var isFinished: Bool {
        state.withLock { $0.isFinished }
    }

    // ADR 0003 D43
    var sentThrough: UInt64 {
        state.withLock { $0.sentThrough }
    }

    // ADR 0003 D44
    var heard: (through: UInt64, lastVoice: UInt64) {
        state.withLock { ($0.sentThrough, $0.voiceThrough) }
    }

    var hasSent: Bool {
        state.withLock { $0.sentFrames > 0 }
    }

    // ADR 0003 D234
    var interruption: Interruption? {
        state.withLock { $0.silence?.cause }
    }

    // ADR 0003 D234
    func breakOff(for cause: Interruption, at now: UInt64) {
        state.withLock { state in
            guard state.silence == nil else {
                if cause == .loss { state.silence?.cause = .loss }
                return
            }
            guard cause == .loss || state.sentFrames > 0 else { return }
            state.silence = Silence(
                cause: cause, since: state.sentThrough > 0 ? state.sentThrough : now)
        }
    }

    // ADR 0003 D235
    func missed(by end: UInt64) -> Duration {
        state.withLock { $0.missed + ($0.silence?.unheard(until: end) ?? .zero) }
    }

    var bridgedSeconds: Double {
        state.withLock { $0.bridgedBefore + ($0.handover?.bridgedSeconds ?? 0) }
    }

    // ADR 0003 D228
    func lose(_ source: Source) {
        state.withLock { state in
            guard !state.isFinished, var handover = state.handover else { return }
            let before = state.sentFrames
            defer { resume(after: before, in: &state) }
            for (buffer, origin) in handover.lose(source == .bridge ? .bridge : .headset) {
                send(buffer, from: origin == .bridge ? .bridge : .microphone, in: &state)
            }
            state.handover = handover
        }
        deliver()
    }

    // ADR 0003 D229
    func move(bridged: Bool) {
        state.withLock { state in
            guard !state.isFinished else { return }
            drain(&state)
            state.bridgedBefore += state.handover?.bridgedSeconds ?? 0
            state.handover = bridged ? BridgeHandover() : nil
        }
        deliver()
    }

    func receive(_ captured: CapturedBuffer, from source: Source) {
        let ends = state.withLock { state -> Bool in
            guard !state.isFinished else { return false }
            let before = state.sentFrames
            defer { resume(after: before, in: &state) }
            guard var handover = state.handover else {
                send(captured, from: source, in: &state)
                return false
            }
            let outcome = handover.receive(
                captured, from: source == .bridge ? .bridge : .headset)
            state.handover = handover
            for (buffer, origin) in outcome.send {
                send(buffer, from: origin == .bridge ? .bridge : .microphone, in: &state)
            }
            if outcome.endsBridge {
                // ADR 0003 D45
                flush(.bridge, in: &state)
            }
            return outcome.endsBridge
        }
        deliver()
        if ends {
            DispatchQueue.global(qos: .userInitiated).async(execute: bridgeEnded)
        }
    }

    // ADR 0003 D235
    private func resume(after frames: AVAudioFramePosition, in state: inout State) {
        guard let silence = state.silence, state.sentFrames > frames else { return }
        let sent = AVAudioTime.hostTime(
            forSeconds: Double(state.sentFrames - frames) / Self.format.sampleRate)
        state.missed += silence.unheard(until: state.sentThrough - min(state.sentThrough, sent))
        state.silence = nil
    }

    // ADR 0003 D46
    func finish() {
        state.withLock { state in
            guard !state.isFinished else { return }
            drain(&state)
            state.isFinished = true
        }
        deliver()
        continuation.finish()
    }

    private func drain(_ state: inout State) {
        if var handover = state.handover {
            for (buffer, origin) in handover.finish() {
                send(buffer, from: origin == .bridge ? .bridge : .microphone, in: &state)
            }
            state.handover = handover
        }
        flush(.bridge, in: &state)
        flush(.microphone, in: &state)
    }

    // ADR 0003 D47
    private func deliver() {
        delivering.withLock { _ in
            let ready = state.withLock { state in
                defer { state.outbox.removeAll(keepingCapacity: true) }
                return state.outbox
            }
            for buffer in ready {
                continuation.yield(buffer)
            }
        }
    }

    private func send(_ captured: CapturedBuffer, from source: Source, in state: inout State) {
        let pcm = captured.buffer
        // ADR 0003 D48
        guard !meetingTrack || captured.time.isHostTimeValid else {
            flush(source, in: &state)
            return
        }
        do {
            if let converter = state.converters[source],
                converter.source != pcm.format
                    || state.trackClocks[source]?.hasGap(before: captured.time.hostTime) == true
            {
                if meetingTrack {
                    flush(source, in: &state)
                } else {
                    emit(try converter.flush(), at: captured.time, in: &state)
                    state.converters[source] = nil
                }
            }
            if state.converters[source] == nil {
                state.converters[source] = try FormatConverter(from: pcm.format, to: Self.format)
            }
            if let converter = state.converters[source] {
                let converted = try converter.convert(pcm)
                if meetingTrack {
                    var clock =
                        state.trackClocks[source]
                        ?? TrackClock(
                            firstOutputFrame: state.sentFrames, inputRate: pcm.format.sampleRate)
                    clock.inputFrames += AVAudioFramePosition(pcm.frameLength)
                    clock.inputEnd = captured.end
                    state.trackClocks[source] = clock
                    emit(converted, at: clock.time(at: state.sentFrames), in: &state)
                } else {
                    emit(converted, at: captured.time, in: &state)
                }
            }
        } catch {
            if meetingTrack {
                state.converters[source] = nil
                state.trackClocks[source] = nil
            }
            Log.audio.error("a buffer could not be converted and is dropped: \(error)")
        }
    }

    private func flush(_ source: Source, in state: inout State) {
        guard let converter = state.converters[source] else { return }
        state.converters[source] = nil
        let clock = state.trackClocks.removeValue(forKey: source)
        do {
            emit(try converter.flush(), at: clock?.time(at: state.sentFrames), in: &state)
        } catch {
            Log.audio.error("a resampler's tail could not be flushed: \(error)")
        }
    }

    private func emit(_ pcm: AVAudioPCMBuffer, at time: AVAudioTime?, in state: inout State) {
        guard pcm.frameLength > 0 else { return }
        let rate = Self.format.sampleRate
        let stamped =
            if let time, time.isHostTimeValid {
                AVAudioTime(hostTime: time.hostTime, sampleTime: state.sentFrames, atRate: rate)
            } else {
                AVAudioTime(sampleTime: state.sentFrames, atRate: rate)
            }
        let level = AudioLevel(measuring: pcm)
        if let time, time.isHostTimeValid {
            let end =
                time.hostTime + AVAudioTime.hostTime(forSeconds: Double(pcm.frameLength) / rate)
            state.sentThrough = max(state.sentThrough, end)
            state.noise.add(level.decibels)
            if level.decibels >= state.noise.voiceThreshold {
                state.voiceThrough = max(state.voiceThrough, end)
            }
        }
        state.sentFrames += AVAudioFramePosition(pcm.frameLength)
        state.outbox.append(CapturedBuffer(buffer: pcm, time: stamped, level: level))
    }
}
