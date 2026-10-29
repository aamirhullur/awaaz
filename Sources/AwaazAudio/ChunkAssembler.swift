import AVFAudio

/// Gathers a device's I/O cycles (about 10 ms each, interleaved Float32) into 20 ms buffers,
/// deinterleaved, each stamped with the host time of its first frame.
///
/// 20 ms rather than the 100 ms it used to be: a take's first audio reached the pill and the
/// recognizer a full buffer after the microphone ran, and every encoder step of the live
/// recognizer waited for the buffer that held its end.
///
/// Pure, so it is tested without a device. A cycle that does not follow on from the last one in
/// the device's sample time (the HAL skipped cycles under load) ends the buffer filling, so a
/// buffer never spans a gap and its host time holds for every frame in it.
struct ChunkAssembler {
    /// A finished buffer and the host time of its first frame, when the device gave one.
    struct Chunk {
        let buffer: AVAudioPCMBuffer
        let hostTime: UInt64?
    }

    /// Seconds of audio in each buffer.
    static let bufferSeconds = 0.02

    let format: AVAudioFormat
    private let size: AVAudioFrameCount
    private var pending: Chunk?
    /// The device sample time the next cycle should start at, nil before the first.
    private var expected: Float64?

    /// An assembler for buffers in `format`, which must be Float32 and deinterleaved.
    init(format: AVAudioFormat) {
        self.format = format
        size = AVAudioFrameCount((format.sampleRate * Self.bufferSeconds).rounded())
    }

    /// Adds one cycle of `frames` frames of `channels` interleaved samples, which began at
    /// `sampleTime` on the device's clock and at `hostTime` when known; returns the buffers it
    /// completed, oldest first.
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
                // A cycle with fewer channels than the format repeats its first.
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

    /// The buffer filling, however short, when it has frames.
    mutating func take() -> Chunk? {
        defer { pending = nil }
        guard let pending, pending.buffer.frameLength > 0 else { return nil }
        return pending
    }
}
