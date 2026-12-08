// ADR 0003 D209
/// When a phrase of one track opens and ends, judged on its 20 ms buckets: a phrase is what one person says up to a pause, and it turns final at once when they stop.
public struct PhraseRule: Sendable {
    /// What a bucket did to the phrase. Bucket numbers count every bucket the rule was given.
    public enum Event: Sendable, Equatable {
        /// A phrase opened; its audio starts at bucket `start`, a pad before its first voice.
        case opened(start: Int)
        /// The open phrase ended; its audio ends before bucket `end`, a pad after its last voice, and `level` is the RMS of its voiced buckets.
        case ended(end: Int, level: Float)
    }

    // ADR 0003 D210
    static let bucket = 0.02
    /// The silence that ends a phrase, in seconds.
    public static let pause = 0.6
    static let speech = 1.0
    static let quiet = 1.2
    static let pad = 0.2
    static let group = 0.1

    static let pauseBuckets = buckets(pause)
    static let speechBuckets = buckets(speech)
    static let quietBuckets = buckets(quiet)
    static let padBuckets = buckets(pad)
    static let groupBuckets = buckets(group)

    private struct Stretch {
        let start: Int
        var lastVoice: Int
        var voiced = 0
        var power: Float = 0
        var isOpen = false
        var group: (power: Float, count: Int) = (0, 0)
    }

    /// How many buckets the rule was given.
    public private(set) var count = 0
    private var floor = 0
    private var stretch: Stretch?
    private var recent: [Float] = []

    /// Creates a rule with no phrase open.
    public init() {}

    /// Whether a phrase is open.
    public var isOpen: Bool { stretch?.isOpen == true }

    /// The RMS of the open phrase's voiced buckets so far, nil when none is open.
    public var openLevel: Float? {
        guard let stretch, stretch.isOpen else { return nil }
        return Self.level(stretch)
    }

    /// The earliest bucket a phrase not yet opened can start at.
    public var settled: Int {
        if let stretch, !stretch.isOpen { return stretch.start }
        return max(floor, count - Self.padBuckets)
    }

    /// Adds the next bucket, its RMS and whether it holds a voice over the track's noise floor, and returns what it did, in order.
    public mutating func add(rms: Float, voiced: Bool) -> [Event] {
        let wasOpen = isOpen
        let index = count
        count += 1
        defer {
            recent.append(rms)
            if recent.count > Self.padBuckets { recent.removeFirst() }
        }
        if voiced, stretch == nil {
            let start = max(floor, index - Self.padBuckets)
            var begun = Stretch(start: start, lastVoice: index)
            for before in recent.suffix(index - start) {
                Self.measure(before, into: &begun)
            }
            stretch = begun
        }
        guard var current = stretch else { return [] }
        if voiced {
            current.lastVoice = index
            current.voiced += 1
            current.power += rms * rms
        }
        Self.measure(rms, into: &current)
        stretch = current
        // ADR 0003 D209
        var events: [Event] = current.isOpen && !wasOpen ? [.opened(start: current.start)] : []
        let silent = index - current.lastVoice
        if silent >= Self.quietBuckets
            || (silent >= Self.pauseBuckets && current.voiced >= Self.speechBuckets)
        {
            events += finish()
        }
        return events
    }

    /// Ends what is open where the track breaks, at a gap, a skip or its end, and returns what that did; the next phrase cannot start before here.
    public mutating func close() -> [Event] {
        defer {
            floor = count
            recent = []
        }
        var events: [Event] = []
        if var current = stretch, !current.isOpen, Self.speaks(current.group) {
            current.isOpen = true
            stretch = current
            events.append(.opened(start: current.start))
        }
        return events + finish()
    }

    private mutating func finish() -> [Event] {
        defer { stretch = nil }
        guard let stretch, stretch.isOpen else { return [] }
        return [
            .ended(
                end: min(stretch.lastVoice + 1 + Self.padBuckets, count), level: Self.level(stretch)
            )
        ]
    }

    private static func measure(_ rms: Float, into stretch: inout Stretch) {
        stretch.group.power += rms * rms
        stretch.group.count += 1
        guard stretch.group.count == groupBuckets else { return }
        defer { stretch.group = (0, 0) }
        if speaks(stretch.group) {
            stretch.isOpen = true
        }
    }

    private static func speaks(_ group: (power: Float, count: Int)) -> Bool {
        group.count > 0
            && AudioLevel.decibels((group.power / Float(group.count)).squareRoot())
                >= AudioLevel.speechFloor
    }

    private static func level(_ stretch: Stretch) -> Float {
        stretch.voiced > 0 ? (stretch.power / Float(stretch.voiced)).squareRoot() : 0
    }

    private static func buckets(_ seconds: Double) -> Int {
        Int((seconds / bucket).rounded())
    }
}
