import AVFAudio

/// How long a take keeps listening after the key is let go. A release often lands on the last
/// word's last sound, so the take hears on past it; but most releases come after the voice has
/// stopped, and then the wait is only silence. So the tail ends once the voice has been quiet
/// for `quiet`, never before `minimum` and never after `maximum`.
///
/// Chosen on 99 takes on the Mac's microphone (2026-10-03): the voice was still going past the
/// release in about one take in five, and in most of the rest it had stopped well before it. A
/// tail of at least 80 ms, then 100 ms of quiet, cut the median tail from about 250 ms to 80,
/// and Parakeet Unified heard the same words as with the whole tail in all but one word of
/// 2,036: a lone "One" it dropped though the word ended 280 ms before the cut.
///
/// A voice that had already been quiet for `settled` when the key was let go has nothing more
/// to say: the tail then ends as soon as the audio reaches the release, without the minimum.
/// On 120 takes (2026-10-07) the whole-take pass heard the same words with the last 190 ms cut
/// from a take that ended quiet, 4.0 percent wrong either way.
public struct ReleaseTail: Sendable, Equatable {
    /// Always heard past the release, whatever the level.
    public let minimum: Duration
    /// Past the minimum, the take ends once the voice has been quiet this long; nil for a tail
    /// of fixed length.
    public let quiet: Duration?
    /// Never heard longer than this past the release.
    public let maximum: Duration
    /// A voice last heard this long before the release needs no tail at all; nil to always
    /// hear the minimum.
    public let settled: Duration?

    public init(
        minimum: Duration, quiet: Duration?, maximum: Duration, settled: Duration? = nil
    ) {
        self.minimum = minimum
        self.quiet = quiet
        self.maximum = maximum
        self.settled = settled
    }

    /// A tail of `length` whatever the take sounds like.
    public static func fixed(_ length: Duration) -> ReleaseTail {
        ReleaseTail(minimum: length, quiet: nil, maximum: length)
    }

    /// Whether a take released at host time `release` has heard enough: its audio reaches
    /// `through`, and its voice was last heard up to `lastVoice`.
    public func isComplete(release: UInt64, through: UInt64, lastVoice: UInt64) -> Bool {
        let heard = Self.span(from: release, to: through)
        if let settled, through >= release,
            Self.span(from: lastVoice, to: release) >= Self.ticks(settled)
        {
            return true
        }
        guard heard >= Self.ticks(minimum) else { return false }
        guard let quiet else { return true }
        return heard >= Self.ticks(maximum)
            || Self.span(from: lastVoice, to: through) >= Self.ticks(quiet)
    }

    /// Host ticks from `start` to `end`, 0 when `end` is not after it.
    private static func span(from start: UInt64, to end: UInt64) -> UInt64 {
        end > start ? end - start : 0
    }

    static func ticks(_ duration: Duration) -> UInt64 {
        let seconds =
            Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
        return AVAudioTime.hostTime(forSeconds: max(seconds, 0))
    }
}

/// The room's level under a take, from a histogram of its buffers' levels, and how loud a buffer
/// must be to count as a voice over it.
struct NoiseFloor: Sendable {
    /// One count per whole decibel from -100 to 0 dBFS.
    private var counts = [Int](repeating: 0, count: 101)
    private var total = 0

    /// Levels at or under this are a waking microphone's exact zeros, not the room.
    static let ignoredBelow: Float = -90
    /// The floor before enough of the take has been heard to measure it: the Mac's microphone
    /// in a quiet room sat at -44 to -49 dB.
    static let assumed: Float = -50
    /// Buffers needed before the floor is measured rather than assumed: a fifth of a second.
    static let measuredAfter = 10
    /// How far over the floor a voice is, in dB.
    static let voiceMargin: Float = 8
    /// The voice threshold stays in this range: a silent room would otherwise count a breath as
    /// a voice, and a loud one, or a take that is speech throughout, would miss a quiet voice.
    static let voiceRange: ClosedRange<Float> = -60 ... -38

    mutating func add(_ decibels: Float) {
        guard decibels > Self.ignoredBelow else { return }
        counts[min(max(Int((decibels + 100).rounded(.down)), 0), 100)] += 1
        total += 1
    }

    /// The level a fifth of the take's buffers are under, in dBFS.
    var floor: Float {
        guard total >= Self.measuredAfter else { return Self.assumed }
        let target = max(total / 5, 1)
        var seen = 0
        for (index, count) in counts.enumerated() {
            seen += count
            if seen >= target { return Float(index) - 100 }
        }
        return 0
    }

    /// The level a buffer must reach to count as a voice.
    var voiceThreshold: Float {
        min(max(floor + Self.voiceMargin, Self.voiceRange.lowerBound), Self.voiceRange.upperBound)
    }
}
