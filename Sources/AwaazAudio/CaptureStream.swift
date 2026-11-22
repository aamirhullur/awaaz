import AVFAudio
import Synchronization
import os

/// The one way a take's audio leaves capture: as `format`, on one continuous timeline, whatever
/// microphone or pair of microphones it came from.
///
/// Every consumer works at 16 kHz mono (the live recognizer, the take's samples, the recording), so
/// the take is converted once, here, each source through its own resampler kept across its
/// buffers. Every buffer out is stamped with the exact frames sent before it: SpeechAnalyzer
/// fails a session whose audio goes back in time (SFSpeechErrorDomain 17, audioDisordered),
/// which the first bridge's rounded stamps did at the handover. A bridged take runs its buffers through `BridgeHandover`
/// first. Thread safe: the two inputs deliver on their own threads. Buffers are stamped and
/// queued under one lock, so the order the handover chose holds, and handed to the stream
/// outside it: a yield resumes the consumer's task and can wait on that task's own lock, so a
/// yield under `state` made every reader of `sentThrough` wait on the consumer too (Awaaz froze
/// for good on 2026-10-02, a cancel holding the task's lock while the stop read `sentThrough`).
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

    private struct State {
        var handover: BridgeHandover?
        var converters: [Source: FormatConverter] = [:]
        var sentFrames: AVAudioFramePosition = 0
        // ADR 0003 D39
        var sentThrough: UInt64 = 0
        // ADR 0003 D40
        var voiceThrough: UInt64 = 0
        var noise = NoiseFloor()
        var isFinished = false
        var outbox: [CapturedBuffer] = []
    }

    private let state: Mutex<State>
    // ADR 0003 D41
    private let delivering = Mutex(())
    private let continuation: AsyncStream<CapturedBuffer>.Continuation
    // ADR 0003 D42
    private let bridgeEnded: @Sendable () -> Void

    init(
        into continuation: AsyncStream<CapturedBuffer>.Continuation, bridged: Bool = false,
        bridgeEnded: @escaping @Sendable () -> Void = {}
    ) {
        self.continuation = continuation
        self.bridgeEnded = bridgeEnded
        state = Mutex(State(handover: bridged ? BridgeHandover() : nil))
    }

    var isBridged: Bool {
        state.withLock { $0.handover != nil }
    }

    // ADR 0003 D43
    var sentThrough: UInt64 {
        state.withLock { $0.sentThrough }
    }

    // ADR 0003 D44
    var heard: (through: UInt64, lastVoice: UInt64) {
        state.withLock { ($0.sentThrough, $0.voiceThrough) }
    }

    var bridgedSeconds: Double {
        state.withLock { $0.handover?.bridgedSeconds ?? 0 }
    }

    func receive(_ captured: CapturedBuffer, from source: Source) {
        let ends = state.withLock { state -> Bool in
            guard !state.isFinished else { return false }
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

    // ADR 0003 D46
    func finish() {
        state.withLock { state in
            guard !state.isFinished else { return }
            if var handover = state.handover {
                for (buffer, origin) in handover.finish() {
                    send(buffer, from: origin == .bridge ? .bridge : .microphone, in: &state)
                }
                state.handover = handover
            }
            flush(.bridge, in: &state)
            flush(.microphone, in: &state)
            state.isFinished = true
        }
        deliver()
        continuation.finish()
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
        do {
            if let converter = state.converters[source], converter.source != pcm.format {
                // ADR 0003 D48
                emit(try converter.flush(), at: captured.time, in: &state)
                state.converters[source] = nil
            }
            if state.converters[source] == nil {
                state.converters[source] = try FormatConverter(from: pcm.format, to: Self.format)
            }
            if let converter = state.converters[source] {
                emit(try converter.convert(pcm), at: captured.time, in: &state)
            }
        } catch {
            Log.audio.error("a buffer could not be converted and is dropped: \(error)")
        }
    }

    private func flush(_ source: Source, in state: inout State) {
        guard let converter = state.converters[source] else { return }
        state.converters[source] = nil
        do {
            emit(try converter.flush(), at: nil, in: &state)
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
