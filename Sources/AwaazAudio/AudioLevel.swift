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

    /// Measures channel 0 of a tap buffer without allocating; non Float32 data measures as silence.
    public init(measuring buffer: AVReadOnlyAudioPCMBuffer) {
        guard case .float(let samples) = buffer.channelData(0) else {
            self = .silence
            return
        }
        self.init(
            measuring: samples, stride: samples.count > buffer.frameLength ? buffer.stride : 1)
    }

    /// Measures channel 0 of a Float32 buffer; other sample formats measure as silence.
    public init(measuring buffer: AVAudioPCMBuffer) {
        guard case .float(let samples) = buffer.channelData(0) else {
            self = .silence
            return
        }
        let frames = Int(buffer.frameLength)
        self.init(measuring: samples, stride: samples.count > frames ? buffer.stride : 1)
    }

    /// Measures every `stride`th sample, which isolates channel 0 of interleaved data.
    public init(measuring samples: Span<Float>, stride: Int = 1) {
        let step = max(stride, 1)
        var peak: Float = 0
        var sum: Float = 0
        var count = 0
        var index = 0
        while index < samples.count {
            let sample = samples[index]
            let magnitude = sample.magnitude
            if magnitude > peak {
                peak = magnitude
            }
            sum += sample * sample
            count += 1
            index += step
        }
        self.init(peak: peak, rms: count > 0 ? (sum / Float(count)).squareRoot() : 0)
    }

    /// The RMS level in dBFS, never below `silenceDecibels`.
    public var decibels: Float { Self.decibels(rms) }

    /// The peak level in dBFS, never below `silenceDecibels`.
    public var peakDecibels: Float { Self.decibels(peak) }

    /// Converts a linear amplitude to dBFS, clamped at `silenceDecibels`.
    public static func decibels(_ amplitude: Float) -> Float {
        guard amplitude > 0 else { return silenceDecibels }
        return max(20 * log10(amplitude), silenceDecibels)
    }

    /// The RMS level on a 0...1 meter scale where `floor` dB is empty and 0 dB is full.
    public func normalized(floor: Float = -60) -> Float {
        precondition(floor < 0, "the meter floor is a negative dB value")
        return min(max((decibels - floor) / -floor, 0), 1)
    }

    /// Moves `previous` toward this level by `attack` of the gap when rising and `release` when falling, both in 0...1.
    public func smoothed(previous: AudioLevel, attack: Float, release: Float) -> AudioLevel {
        AudioLevel(
            peak: Self.approach(previous.peak, toward: peak, attack: attack, release: release),
            rms: Self.approach(previous.rms, toward: rms, attack: attack, release: release))
    }

    private static func approach(
        _ from: Float, toward to: Float, attack: Float, release: Float
    ) -> Float {
        let fraction = to > from ? attack : release
        return from + (to - from) * min(max(fraction, 0), 1)
    }

    /// The loudest 100 ms of a take must reach this RMS, in dBFS, for it to hold a voice: below
    /// it the take was a tap or room noise.
    public static let speechFloor: Float = -50

    /// A take whose loudest 100 ms stays under this, in dBFS, was a tap or a whisper, though
    /// over the speech floor: on 503 real takes of under 4 s (2026-10-12), all 67 under
    /// -45 dBFS pasted a lone word or two the engine made up, mostly "Yeah.", "Uh" and "you",
    /// and the quietest spoken sentence reached -43, on the MacBook's microphone; a whispered
    /// one reached -47. AirPods speech sat over -25.
    public static let tapCeiling: Float = -45

    /// The RMS of the loudest 100 ms of `samples`, in dBFS.
    public static func loudestWindow(of samples: [Float], sampleRate: Double) -> Float {
        let window = max(Int(sampleRate / 10), 1)
        var loudest: Float = 0
        var start = 0
        while start < samples.count {
            let slice = samples[start..<min(start + window, samples.count)]
            let power = slice.reduce(0) { $0 + $1 * $1 } / Float(slice.count)
            loudest = max(loudest, power)
            start += window
        }
        return loudest > 0 ? 10 * log10(loudest) : -.infinity
    }
}
