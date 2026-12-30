import AVFAudio
import os

// ADR 0003 D22
struct BridgeHandover {
    enum Source: Sendable {
        case bridge
        case headset
    }

    struct Outcome {
        var send: [(CapturedBuffer, Source)] = []
        var endsBridge = false
    }

    private enum Phase {
        case bridging
        // ADR 0003 D23
        case waiting(cutoff: UInt64, held: [CapturedBuffer])
        // ADR 0003 D24
        case live(resumeAt: UInt64?)
    }

    // ADR 0003 D25
    static let stall: Double = 0.3

    private var phase = Phase.bridging
    private var onset = Onset()
    // ADR 0003 D26
    private var bridgeEnd: UInt64?
    private(set) var bridgedSeconds: Double = 0

    var isLive: Bool {
        if case .live = phase { true } else { false }
    }

    mutating func receive(_ buffer: CapturedBuffer, from source: Source) -> Outcome {
        // ADR 0003 D27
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
            // ADR 0003 D28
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

    // ADR 0003 D29
    mutating func finish() -> [(CapturedBuffer, Source)] {
        guard case .waiting(_, let held) = phase else { return [] }
        phase = .live(resumeAt: nil)
        return held.map { ($0, .headset) }
    }

    // ADR 0003 D228
    mutating func lose(_ source: Source) -> [(CapturedBuffer, Source)] {
        switch (phase, source) {
        case (.live, _):
            return []
        case (.waiting(_, let held), .bridge):
            return goLive(sending: held).send
        case (.bridging, .bridge):
            let held = onset.held
            phase = .live(resumeAt: bridgeEnd)
            onset = Onset()
            return live(held)
        case (_, .headset):
            phase = .bridging
            onset = Onset()
            return []
        }
    }

    private mutating func bridged(
        _ buffer: CapturedBuffer, start: UInt64
    ) -> (CapturedBuffer, Source) {
        bridgeEnd = Self.end(of: buffer, start: start)
        bridgedSeconds += Self.seconds(of: buffer)
        return (buffer, .bridge)
    }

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

    // ADR 0003 D30
    private mutating func headsetSpeaks(_ buffer: CapturedBuffer, start: UInt64) -> Outcome {
        guard let (cutoff, spoken) = onset.receive(buffer, at: start) else { return Outcome() }
        guard let bridgeEnd else {
            // ADR 0003 D31
            return goLive(sending: spoken)
        }
        guard bridgeEnd < cutoff else {
            // ADR 0003 D32
            phase = .live(resumeAt: bridgeEnd)
            return Outcome(send: live(spoken), endsBridge: true)
        }
        phase = .waiting(cutoff: cutoff, held: spoken)
        return Outcome()
    }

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

    private static func trim(
        _ captured: CapturedBuffer, before instant: UInt64, start: UInt64
    ) -> CapturedBuffer? {
        slice(
            captured,
            from: frames(from: start, to: instant, rate: captured.buffer.format.sampleRate))
    }

    private static func keep(
        _ captured: CapturedBuffer, before instant: UInt64, start: UInt64
    ) -> CapturedBuffer? {
        let count = frames(from: start, to: instant, rate: captured.buffer.format.sampleRate)
        return slice(captured, from: 0, count: count)
    }

    // ADR 0003 D33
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
    // ADR 0003 D34
    struct Onset {
        static let settle: Double = 0.5
        static let zeroRun: Double = 0.001

        // ADR 0003 D35
        private var start: UInt64?
        private(set) var held: [CapturedBuffer] = []
        // ADR 0003 D36
        private var zeros = 0

        // ADR 0003 D37
        mutating func receive(
            _ captured: CapturedBuffer, at time: UInt64
        ) -> (start: UInt64, buffers: [CapturedBuffer])? {
            let pcm = captured.buffer
            let rate = pcm.format.sampleRate
            let limit = max(Int(rate * Self.zeroRun), 1)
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
    func isExactZero(at frame: Int) -> Bool {
        if let data = floatChannelData?[0] { return data[frame * stride] == 0 }
        if let data = int16ChannelData?[0] { return data[frame * stride] == 0 }
        return false
    }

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
