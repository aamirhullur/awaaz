import AVFAudio

// ADR 0003 D167
/// Cuts a stream of buffers into fixed-length buckets and reports the RMS of channel 0 in each.
public struct LevelBucketer: Sendable {
    /// The length of one bucket in seconds.
    public let duration: Double

    private var frames = 0
    private var sumOfSquares: Float = 0

    /// A bucketer for buckets of `duration` seconds, 80 ms by default.
    public init(duration: Double = 0.08) {
        precondition(duration > 0, "a bucket has a positive length")
        self.duration = duration
    }

    // ADR 0003 D166
    /// Adds one buffer and returns the RMS of every bucket it completed, oldest first.
    public mutating func add(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let framesPerBucket = max(1, Int((buffer.format.sampleRate * duration).rounded()))
        let samples = buffer.floatChannelData?[0]
        let stride = buffer.stride
        var completed: [Float] = []
        for frame in 0..<Int(buffer.frameLength) {
            let sample = samples?[frame * stride] ?? 0
            sumOfSquares += sample * sample
            frames += 1
            guard frames >= framesPerBucket else { continue }
            completed.append((sumOfSquares / Float(frames)).squareRoot())
            frames = 0
            sumOfSquares = 0
        }
        return completed
    }
}
