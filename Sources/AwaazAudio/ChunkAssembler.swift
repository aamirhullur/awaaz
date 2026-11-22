import AVFAudio

// ADR 0003 D49
struct ChunkAssembler {
    struct Chunk {
        let buffer: AVAudioPCMBuffer
        let hostTime: UInt64?
    }

    static let bufferSeconds = 0.02

    let format: AVAudioFormat
    private let size: AVAudioFrameCount
    private var pending: Chunk?
    // ADR 0003 D50
    private var expected: Float64?

    // ADR 0003 D51
    init(format: AVAudioFormat) {
        self.format = format
        size = AVAudioFrameCount((format.sampleRate * Self.bufferSeconds).rounded())
    }

    // ADR 0003 D52
    mutating func append(
        _ samples: UnsafePointer<Float>, frames: Int, channels: Int, sampleTime: Float64,
        hostTime: UInt64?
    ) -> [Chunk] {
        var completed: [Chunk] = []
        if let expected, abs(sampleTime - expected) >= 1, let partial = take() {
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

    mutating func take() -> Chunk? {
        defer { pending = nil }
        guard let pending, pending.buffer.frameLength > 0 else { return nil }
        return pending
    }
}
