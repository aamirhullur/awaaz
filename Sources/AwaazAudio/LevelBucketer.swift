import AVFAudio

/// Cuts a stream of buffers into fixed-length buckets and reports the RMS of channel 0 in each.
/// Buckets are counted in samples, not by arrival, so a level trace advances at the audio's own
/// pace whatever buffer size the tap delivers; four 20 ms capture buffers complete one 80 ms
/// bucket.
public struct LevelBucketer: Sendable {
    /// The length of one bucket in seconds.
    public let duration: Double

    private var sampleRate: Double = 0
    private var framesPerBucket = 0
    private var frames = 0
    private var sumOfSquares: Float = 0

    /// A bucketer for buckets of `duration` seconds, 80 ms by default.
    public init(duration: Double = 0.08) {
        precondition(duration > 0, "a bucket has a positive length")
        self.duration = duration
    }

    /// Adds one buffer and returns the RMS of every bucket it completed, oldest first. A partial
    /// bucket carries over to the next buffer; non Float32 data counts as silence.
    public mutating func add(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let rate = buffer.format.sampleRate
        guard rate > 0 else { return [] }
        if rate != sampleRate {
            sampleRate = rate
            framesPerBucket = max(1, Int((rate * duration).rounded()))
        }
        let count = Int(buffer.frameLength)
        guard case .float(let samples) = buffer.channelData(0) else {
            return add(silentFrames: count)
        }
        let step = samples.count > count ? max(buffer.stride, 1) : 1
        var completed: [Float] = []
        var index = 0
        for _ in 0..<count {
            guard index < samples.count else { break }
            let sample = samples[index]
            sumOfSquares += sample * sample
            frames += 1
            index += step
            if frames == framesPerBucket {
                completed.append(closeBucket())
            }
        }
        return completed
    }

    private mutating func add(silentFrames count: Int) -> [Float] {
        var completed: [Float] = []
        var remaining = count
        while remaining > 0 {
            let taken = min(remaining, framesPerBucket - frames)
            frames += taken
            remaining -= taken
            if frames == framesPerBucket {
                completed.append(closeBucket())
            }
        }
        return completed
    }

    private mutating func closeBucket() -> Float {
        let rms = (sumOfSquares / Float(frames)).squareRoot()
        frames = 0
        sumOfSquares = 0
        return rms
    }
}
