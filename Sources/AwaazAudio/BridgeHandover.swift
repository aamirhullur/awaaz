import AVFAudio

// ADR 0003 D22
struct BridgeHandover {
    typealias Source = CaptureStream.Source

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
        guard buffer.time.isHostTimeValid else {
            return source == .microphone ? goLive(sending: [buffer]) : Outcome()
        }
        switch (phase, source) {
        case (.live, .bridge):
            return Outcome()
        case (.live, .microphone):
            return Outcome(send: live(buffer))
        case (.bridging, .bridge):
            return Outcome(send: [bridged(buffer)])
        case (.waiting(let cutoff, let held), .bridge):
            var outcome = buffer.end >= cutoff ? goLive(sending: held) : Outcome()
            if let kept = buffer.keeping(before: cutoff) {
                outcome.send.insert(bridged(kept), at: 0)
            }
            return outcome
        case (.waiting(let cutoff, var held), .microphone):
            held.append(buffer)
            // ADR 0003 D28
            let longest = AVAudioTime.hostTime(forSeconds: Onset.settle + Self.stall)
            guard buffer.end <= cutoff + longest else { return goLive(sending: held) }
            phase = .waiting(cutoff: cutoff, held: held)
            return Outcome()
        case (.bridging, .microphone):
            return headsetSpeaks(buffer)
        }
    }

    // ADR 0003 D29
    mutating func finish() -> [(CapturedBuffer, Source)] {
        guard case .waiting(_, let held) = phase else { return [] }
        phase = .live(resumeAt: nil)
        return held.map { ($0, .microphone) }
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
            return held.flatMap { live($0) }
        case (_, .microphone):
            phase = .bridging
            onset = Onset()
            return []
        }
    }

    private mutating func bridged(_ buffer: CapturedBuffer) -> (CapturedBuffer, Source) {
        bridgeEnd = buffer.end
        bridgedSeconds += buffer.seconds
        return (buffer, .bridge)
    }

    private mutating func live(_ buffer: CapturedBuffer) -> [(CapturedBuffer, Source)] {
        guard case .live(let resumeAt?) = phase, buffer.time.isHostTimeValid else {
            return [(buffer, .microphone)]
        }
        guard buffer.end > resumeAt else { return [] }
        phase = .live(resumeAt: nil)
        return buffer.dropping(before: resumeAt).map { [($0, .microphone)] } ?? []
    }

    private mutating func goLive(sending held: [CapturedBuffer]) -> Outcome {
        phase = .live(resumeAt: nil)
        return Outcome(send: held.map { ($0, .microphone) }, endsBridge: true)
    }

    // ADR 0003 D30
    private mutating func headsetSpeaks(_ buffer: CapturedBuffer) -> Outcome {
        guard let (cutoff, spoken) = onset.receive(buffer) else { return Outcome() }
        guard let bridgeEnd else {
            // ADR 0003 D31
            return goLive(sending: spoken)
        }
        guard bridgeEnd < cutoff else {
            // ADR 0003 D32
            phase = .live(resumeAt: bridgeEnd)
            return Outcome(send: spoken.flatMap { live($0) }, endsBridge: true)
        }
        phase = .waiting(cutoff: cutoff, held: spoken)
        return Outcome()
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
            _ captured: CapturedBuffer
        ) -> (start: UInt64, buffers: [CapturedBuffer])? {
            let pcm = captured.buffer
            let rate = pcm.format.sampleRate
            let limit = max(Int(rate * Self.zeroRun), 1)
            var from: Int?
            for frame in 0..<Int(pcm.frameLength) {
                guard pcm.isExactZero(at: frame) else {
                    zeros = 0
                    if start == nil {
                        let before = AVAudioTime.hostTime(forSeconds: Double(frame) / rate)
                        start = captured.time.hostTime + before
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
            if let real = captured.slice(from: from ?? 0) { held.append(real) }
            guard captured.end - start >= AVAudioTime.hostTime(forSeconds: Self.settle) else {
                return nil
            }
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
