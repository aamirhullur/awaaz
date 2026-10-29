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
        /// The microphone the take is on.
        case microphone
        /// The Mac's microphone carrying a Bluetooth take until the headset delivers.
        case bridge
    }

    private struct State {
        /// The handover of a bridged take, nil for every other take.
        var handover: BridgeHandover?
        var converters: [Source: FormatConverter] = [:]
        var sentFrames: AVAudioFramePosition = 0
        /// Where the audio sent so far ends, in host time.
        var sentThrough: UInt64 = 0
        /// Where the last buffer loud enough to be a voice ends, in host time.
        var voiceThrough: UInt64 = 0
        /// The room's level under the take, which a voice must clear.
        var noise = NoiseFloor()
        var isFinished = false
        /// Buffers stamped and waiting to go out, oldest first.
        var outbox: [CapturedBuffer] = []
    }

    private let state: Mutex<State>
    /// Held while buffers go out, so two inputs draining at once keep the outbox's order. Never
    /// taken with `state` held, and nothing but delivery takes it.
    private let delivering = Mutex(())
    private let continuation: AsyncStream<CapturedBuffer>.Continuation
    /// Called once, off the input's thread, when the bridge has handed over and can stop.
    private let bridgeEnded: @Sendable () -> Void

    /// A stream into `continuation`; `bridged` when a bridge carries the start of the take.
    init(
        into continuation: AsyncStream<CapturedBuffer>.Continuation, bridged: Bool = false,
        bridgeEnded: @escaping @Sendable () -> Void = {}
    ) {
        self.continuation = continuation
        self.bridgeEnded = bridgeEnded
        state = Mutex(State(handover: bridged ? BridgeHandover() : nil))
    }

    /// Whether a bridge carries the start of the take.
    var isBridged: Bool {
        state.withLock { $0.handover != nil }
    }

    /// Where the audio sent so far ends, in host time: the instant the take is heard up to.
    var sentThrough: UInt64 {
        state.withLock { $0.sentThrough }
    }

    /// Where the audio sent so far ends and where the voice in it was last heard, in host time:
    /// what a stop needs to tell whether the take has heard the voice out.
    var heard: (through: UInt64, lastVoice: UInt64) {
        state.withLock { ($0.sentThrough, $0.voiceThrough) }
    }

    /// Seconds of the take the bridge carried, 0 without one.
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
                // The bridge's resampler still holds its last few milliseconds.
                flush(.bridge, in: &state)
            }
            return outcome.endsBridge
        }
        deliver()
        if ends {
            DispatchQueue.global(qos: .userInitiated).async(execute: bridgeEnded)
        }
    }

    /// Sends what the handover still holds and what the resamplers still hold, and ends the
    /// stream. Buffers that arrive later are dropped. Call once both inputs have stopped.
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

    /// Hands every queued buffer to the stream, in order, with `state` released.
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
                // The source restarted on another format: its old resampler's tail goes first.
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

    /// Stamps `pcm` with the frames sent before it and the host time of its source buffer.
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
