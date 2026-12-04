import AVFAudio

// ADR 0003 D49
struct ChunkAssembler {
    struct Chunk {
        let buffer: AVAudioPCMBuffer
        let hostTime: UInt64?
    }

    static let bufferSeconds = 0.02

    let format: AVAudioFormat
    private let splitOnHostClockBreak: Bool
    private let size: AVAudioFrameCount
    private var pending: Chunk?
    // ADR 0003 D50
    private var expected: Float64?

    // ADR 0003 D51
    init(format: AVAudioFormat, splitOnHostClockBreak: Bool = false) {
        self.format = format
        self.splitOnHostClockBreak = splitOnHostClockBreak
        size = AVAudioFrameCount((format.sampleRate * Self.bufferSeconds).rounded())
    }

    // ADR 0003 D52
    mutating func append(
        _ samples: UnsafePointer<Float>, frames: Int, channels: Int, sampleTime: Float64,
        hostTime: UInt64?
    ) -> [Chunk] {
        var completed: [Chunk] = []
        let sampleGap = expected.map { abs(sampleTime - $0) >= 1 } ?? false
        if sampleGap || hostClockBreak(at: hostTime), let partial = take() {
            completed.append(partial)
        }
        expected = sampleTime + Float64(frames)
        var offset = 0
        while offset < frames {
            if pending == nil {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) else {
                    break
                }
                let start = hostTime.map {
                    $0 + AVAudioTime.hostTime(forSeconds: Double(offset) / format.sampleRate)
                }
                pending = Chunk(buffer: buffer, hostTime: start)
            }
            guard let chunk = pending, let target = chunk.buffer.floatChannelData else { break }
            let filled = Int(chunk.buffer.frameLength)
            let count = min(frames - offset, Int(size) - filled)
            for channel in 0..<Int(format.channelCount) {
                let source = channel < channels ? channel : 0
                for frame in 0..<count {
                    target[channel][filled + frame] = samples[(offset + frame) * channels + source]
                }
            }
            chunk.buffer.frameLength += AVAudioFrameCount(count)
            offset += count
            if chunk.buffer.frameLength == size, let full = take() {
                completed.append(full)
            }
        }
        return completed
    }

    private func hostClockBreak(at hostTime: UInt64?) -> Bool {
        guard splitOnHostClockBreak, let pending else { return false }
        switch (pending.hostTime, hostTime) {
        case (let start?, let next?):
            let rate = format.sampleRate
            let end =
                start + AVAudioTime.hostTime(forSeconds: Double(pending.buffer.frameLength) / rate)
            return max(end, next) - min(end, next) > AVAudioTime.hostTime(forSeconds: 1 / rate)
        case (nil, nil):
            return false
        default:
            return true
        }
    }

    mutating func take() -> Chunk? {
        defer { pending = nil }
        guard let pending, pending.buffer.frameLength > 0 else { return nil }
        return pending
    }
}
