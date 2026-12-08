import AVFAudio

// ADR 0003 D212
/// Follows one track's audio and says when it first sounds, when it has carried nothing but exact zeros for `window` seconds, and when sound comes back.
public struct ZeroRun: Sendable {
    public enum Change: Equatable, Sendable {
        case silent
        case sounding
    }

    // ADR 0003 D213
    public static let window = 3.0

    private(set) var zeros: AVAudioFrameCount = 0
    private var state: Change?

    public init() {}

    /// Counts `buffer` into the run: `.sounding` at the first sound and at sound after silence, `.silent` once the zeros reach `window`, nil otherwise. Once silent it counts no more zeros until sound comes back.
    public mutating func add(_ buffer: AVAudioPCMBuffer) -> Change? {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return nil }
        let now: Change
        if buffer.hasSound {
            zeros = 0
            now = .sounding
        } else {
            // ADR 0003 D212
            guard state != .silent else { return nil }
            zeros += buffer.frameLength
            guard Double(zeros) >= Self.window * buffer.format.sampleRate else { return nil }
            now = .silent
        }
        guard state != now else { return nil }
        state = now
        return now
    }
}

extension AVAudioPCMBuffer {
    var hasSound: Bool {
        guard let data = floatChannelData else { return false }
        return (0..<Int(format.channelCount)).contains { channel in
            UnsafeBufferPointer(start: data[channel], count: Int(frameLength)).contains { $0 != 0 }
        }
    }
}
