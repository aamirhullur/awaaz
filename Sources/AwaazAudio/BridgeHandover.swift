import AVFAudio
import os

/// Where a Bluetooth take's audio comes from, moment by moment: the Mac's microphone until the
/// headset delivers, the headset after.
///
/// A headset switching to its call profile delivers a faint burst, then up to half a second of
/// exact zeros, before real audio. The bridge fills that gap: its buffers go out until the
/// headset's audio is real (see `Onset`), the headset's after it, cut at that instant by host
/// time so nothing is heard twice or lost. Buffers keep their own formats and times;
/// `CaptureStream` makes one stream of them.
struct BridgeHandover {
    enum Source: Sendable {
        case bridge
        case headset
    }

    /// What one arriving buffer produces: the buffers to send, in order, each with where it came
    /// from, and whether the bridge has done its job and can stop.
    struct Outcome {
        var send: [(CapturedBuffer, Source)] = []
        var endsBridge = false
    }

    private enum Phase {
        /// The headset is still silent; the bridge carries the take.
        case bridging
        /// The headset has spoken from `cutoff`; its buffers wait until the bridge reaches it.
        case waiting(cutoff: UInt64, held: [CapturedBuffer])
        /// The headset carries the take; its audio before `resumeAt` was already sent by the
        /// bridge and is dropped.
        case live(resumeAt: UInt64?)
    }

    /// How long the headset holds its audio past the cutoff for a bridge that stops delivering
    /// before it gets there, after which the audio goes out anyway.
    static let stall: Double = 0.3

    private var phase = Phase.bridging
    private var onset = Onset()
    /// Where the last bridge buffer sent ends, in host time.
    private var bridgeEnd: UInt64?
    /// Seconds of the take the bridge carried.
    private(set) var bridgedSeconds: Double = 0

    /// Whether the headset carries the take.
    var isLive: Bool {
        if case .live = phase { true } else { false }
    }

    mutating func receive(_ buffer: CapturedBuffer, from source: Source) -> Outcome {
        // Every cut is on host time; a buffer without it cannot be placed, so the headset takes
        // over as it is.
        guard let start = Self.start(of: buffer) else {
            return source == .headset ? goLive(sending: [buffer]) : Outcome()
        }
        switch (phase, source) {
        case (.live, .bridge):
            return Outcome()
        case (.live(let resumeAt), .headset):
            return Outcome(send: live(buffer, start: start, resumeAt: resumeAt))
        case (.bridging, .bridge):
            return Outcome(send: [bridged(buffer, start: start)])
        case (.waiting(let cutoff, let held), .bridge):
            let sent = Self.keep(buffer, before: cutoff, start: start).map {
                [bridged($0, start: start)]
            }
            guard Self.end(of: buffer, start: start) >= cutoff else {
                return Outcome(send: sent ?? [])
            }
            var outcome = goLive(sending: held)
            outcome.send.insert(contentsOf: sent ?? [], at: 0)
            return outcome
        case (.waiting(let cutoff, var held), .headset):
            held.append(buffer)
            // The held audio begins at the cutoff.
            let heldUntil = Self.end(of: buffer, start: start)
            guard heldUntil > cutoff + Self.hostTicks(seconds: Onset.settle + Self.stall) else {
                phase = .waiting(cutoff: cutoff, held: held)
                return Outcome()
            }
            return goLive(sending: held)
        case (.bridging, .headset):
            return headsetSpeaks(buffer, start: start)
        }
    }

    /// The take ended: headset audio held for the cutover goes out, since the bridge will not
    /// reach it now.
    mutating func finish() -> [(CapturedBuffer, Source)] {
        guard case .waiting(_, let held) = phase else { return [] }
        phase = .live(resumeAt: nil)
        return held.map { ($0, .headset) }
    }

    private mutating func bridged(
        _ buffer: CapturedBuffer, start: UInt64
    ) -> (CapturedBuffer, Source) {
        bridgeEnd = Self.end(of: buffer, start: start)
        bridgedSeconds += Self.seconds(of: buffer)
        return (buffer, .bridge)
    }

    /// The headset's buffers once it carries the take, less what the bridge already sent.
    private mutating func live(_ buffers: [CapturedBuffer]) -> [(CapturedBuffer, Source)] {
        buffers.flatMap { buffer -> [(CapturedBuffer, Source)] in
            guard case .live(let resumeAt) = phase, let start = Self.start(of: buffer) else {
                return [(buffer, .headset)]
            }
            return live(buffer, start: start, resumeAt: resumeAt)
        }
    }

    private mutating func live(
        _ buffer: CapturedBuffer, start: UInt64, resumeAt: UInt64?
    ) -> [(CapturedBuffer, Source)] {
        guard let resumeAt else { return [(buffer, .headset)] }
        guard Self.end(of: buffer, start: start) > resumeAt else { return [] }
        phase = .live(resumeAt: nil)
        return Self.trim(buffer, before: resumeAt, start: start).map { [($0, .headset)] } ?? []
    }

    private mutating func goLive(sending held: [CapturedBuffer]) -> Outcome {
        phase = .live(resumeAt: nil)
        return Outcome(send: held.map { ($0, .headset) }, endsBridge: true)
    }

    /// A headset buffer before the headset carries the take: dropped while its audio is not yet
    /// real, else the handover begins where the real audio did.
    private mutating func headsetSpeaks(_ buffer: CapturedBuffer, start: UInt64) -> Outcome {
        guard let (cutoff, spoken) = onset.receive(buffer, at: start) else { return Outcome() }
        guard let bridgeEnd else {
            // The bridge never delivered: the headset takes over from where its audio is real.
            return goLive(sending: spoken)
        }
        guard bridgeEnd < cutoff else {
            // The bridge already covered the start of the real audio: the headset resumes where
            // the bridge ended, however many of its buffers that takes.
            phase = .live(resumeAt: bridgeEnd)
            return Outcome(send: live(spoken), endsBridge: true)
        }
        phase = .waiting(cutoff: cutoff, held: spoken)
        return Outcome()
    }

    // MARK: Cutting on host time

    private static func start(of captured: CapturedBuffer) -> UInt64? {
        captured.time.isHostTimeValid ? captured.time.hostTime : nil
    }

    private static func end(of captured: CapturedBuffer, start: UInt64) -> UInt64 {
        start
            + hostTicks(
                frames: Int(captured.buffer.frameLength), rate: captured.buffer.format.sampleRate)
    }

    private static func seconds(of captured: CapturedBuffer) -> Double {
        Double(captured.buffer.frameLength) / captured.buffer.format.sampleRate
    }

    private static func hostTicks(frames: Int, rate: Double) -> UInt64 {
        hostTicks(seconds: Double(frames) / rate)
    }

    private static func hostTicks(seconds: Double) -> UInt64 {
        AVAudioTime.hostTime(forSeconds: seconds)
    }

    private static func frames(from start: UInt64, to instant: UInt64, rate: Double) -> Int {
        guard instant > start else { return 0 }
        return Int((AVAudioTime.seconds(forHostTime: instant - start) * rate).rounded())
    }

    /// The part of `captured` from `instant` on, nil when none is left.
    private static func trim(
        _ captured: CapturedBuffer, before instant: UInt64, start: UInt64
    ) -> CapturedBuffer? {
        slice(
            captured,
            from: frames(from: start, to: instant, rate: captured.buffer.format.sampleRate))
    }

    /// The part of `captured` before `instant`, nil when none is.
    private static func keep(
        _ captured: CapturedBuffer, before instant: UInt64, start: UInt64
    ) -> CapturedBuffer? {
        let count = frames(from: start, to: instant, rate: captured.buffer.format.sampleRate)
        return slice(captured, from: 0, count: count)
    }

    /// `count` frames of `captured` from `offset`: the buffer itself when that is all of it,
    /// nil when it is nothing. A copy that cannot be made drops the part, logged: sending the
    /// whole buffer instead would play its cut part twice.
    private static func slice(
        _ captured: CapturedBuffer, from offset: Int, count: Int? = nil
    ) -> CapturedBuffer? {
        let length = Int(captured.buffer.frameLength)
        let from = min(max(offset, 0), length)
        let frames = min(count ?? length - from, length - from)
        guard frames > 0 else { return nil }
        guard from > 0 || frames < length else { return captured }
        guard let pcm = captured.buffer.slice(from: from, frames: frames) else {
            Log.audio.error("a cut buffer could not be copied, \(frames) frames dropped")
            return nil
        }
        let time = AVAudioTime(
            hostTime: captured.time.hostTime + hostTicks(frames: from, rate: pcm.format.sampleRate))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }
}

extension BridgeHandover {
    /// Where a headset's real audio begins. Its call profile's faint burst comes before the
    /// zeros, so a first sound is not enough: the audio counts as real once it has run for
    /// `settle` with no run of exact zeros as long as `zeroRun`, which a working microphone's
    /// noise never has. `settle` has to outlast the burst: at 250 ms it did not, the burst ran
    /// 260 to 360 ms in 84 of 105 AirPods takes, the handover landed in it and the zeros after
    /// it (270 ms at the median) went into the take in place of the first words (2026-10-08).
    /// The bridge carries the take while the headset settles, so a longer settle loses nothing.
    struct Onset {
        static let settle: Double = 0.5
        static let zeroRun: Double = 0.001

        /// Where the current stretch of sound began, in host time, and its buffers so far.
        private var start: UInt64?
        private var held: [CapturedBuffer] = []
        /// The exact zeros just before the next frame, across buffers.
        private var zeros = 0

        /// Takes the headset's next buffer, which starts at `time`. Returns where its real audio
        /// began and its buffers from there, once there is `settle` of it.
        mutating func receive(
            _ captured: CapturedBuffer, at time: UInt64
        ) -> (start: UInt64, buffers: [CapturedBuffer])? {
            let pcm = captured.buffer
            let rate = pcm.format.sampleRate
            let limit = max(Int(rate * Self.zeroRun), 1)
            // Where the stretch begins in this buffer, nil when it began in an earlier one.
            var from: Int?
            for frame in 0..<Int(pcm.frameLength) {
                guard pcm.isExactZero(at: frame) else {
                    zeros = 0
                    if start == nil {
                        start = time + BridgeHandover.hostTicks(frames: frame, rate: rate)
                        from = frame
                    }
                    continue
                }
                zeros += 1
                if zeros == limit {
                    start = nil
                    from = nil
                    held = []
                }
            }
            guard let start else { return nil }
            if let from {
                held += BridgeHandover.slice(captured, from: from).map { [$0] } ?? []
            } else {
                held.append(captured)
            }
            let end = BridgeHandover.end(of: captured, start: time)
            guard end - start >= BridgeHandover.hostTicks(seconds: Self.settle) else { return nil }
            defer { self = Onset() }
            return (start, held)
        }
    }
}

extension AVAudioPCMBuffer {
    /// Whether channel 0 holds an exact zero at `frame`. Sample formats other than Float32 and
    /// Int16 never do.
    func isExactZero(at frame: Int) -> Bool {
        if let data = floatChannelData?[0] { return data[frame * stride] == 0 }
        if let data = int16ChannelData?[0] { return data[frame * stride] == 0 }
        return false
    }

    /// A copy of `frames` frames starting at `offset`, in the same format.
    func slice(from offset: Int, frames: Int) -> AVAudioPCMBuffer? {
        guard offset >= 0, frames >= 0, offset + frames <= Int(frameLength),
            let copy = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: AVAudioFrameCount(max(frames, 1)))
        else { return nil }
        copy.frameLength = AVAudioFrameCount(frames)
        let bytesPerFrame = Int(format.streamDescription.pointee.mBytesPerFrame)
        let source = UnsafeMutableAudioBufferListPointer(mutableAudioBufferList)
        let target = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (from, to) in zip(source, target) {
            guard let base = from.mData, let destination = to.mData else { continue }
            destination.copyMemory(
                from: base.advanced(by: offset * bytesPerFrame), byteCount: frames * bytesPerFrame)
        }
        return copy
    }
}
