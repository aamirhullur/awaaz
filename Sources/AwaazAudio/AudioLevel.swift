import AVFAudio
import Foundation

/// Peak and RMS of one buffer as linear amplitude in 0...1.
public struct AudioLevel: Sendable, Equatable {
    public var peak: Float
    public var rms: Float

    /// Where the decibel scale bottoms out; silence reports exactly this.
    public static let silenceDecibels: Float = -100

    /// No signal at all.
    public static let silence = AudioLevel(peak: 0, rms: 0)

    public init(peak: Float, rms: Float) {
        self.peak = peak
        self.rms = rms
    }

    /// Measures channel 0 of a Float32 buffer; other sample formats measure as silence.
    public init(measuring buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
            self = .silence
            return
        }
        let stride = buffer.stride
        var peak: Float = 0
        var sum: Float = 0
        for frame in 0..<Int(buffer.frameLength) {
            let sample = samples[frame * stride]
            peak = max(peak, sample.magnitude)
            sum += sample * sample
        }
        self.init(peak: peak, rms: (sum / Float(buffer.frameLength)).squareRoot())
    }

    /// The RMS level in dBFS, never below `silenceDecibels`.
    public var decibels: Float { Self.decibels(rms) }

    /// Converts a linear amplitude to dBFS, clamped at `silenceDecibels`.
    public static func decibels(_ amplitude: Float) -> Float {
        guard amplitude > 0 else { return silenceDecibels }
        return max(20 * log10(amplitude), silenceDecibels)
    }

    /// The loudest 100 ms of a take must reach this RMS, in dBFS, for it to hold a voice: below it the take was a tap or room noise.
    public static let speechFloor: Float = -50

    // ADR 0003 D161
    /// A take whose loudest 100 ms stays under this, in dBFS, was a tap or a whisper, though over the speech floor.
    public static let tapCeiling: Float = -45

    /// The RMS of the loudest 100 ms of `samples`, in dBFS.
    public static func loudestWindow(of samples: [Float], sampleRate: Double) -> Float {
        let window = max(Int(sampleRate / 10), 1)
        let powers = stride(from: 0, to: samples.count, by: window).map { start -> Float in
            let slice = samples[start..<min(start + window, samples.count)]
            return slice.reduce(0) { $0 + $1 * $1 } / Float(slice.count)
        }
        let loudest = powers.max() ?? 0
        return loudest > 0 ? 10 * log10(loudest) : -.infinity
    }
}
