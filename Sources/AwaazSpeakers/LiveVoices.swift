import Foundation

// ADR 0016 D22
/// The voices of a call as the pass hears it, before the call ends: each window's voices join the nearest voice heard so far, or start one of their own. A voice is never merged or renumbered, so one person can split in two where the sorting at the end would not.
public struct LiveVoices: Sendable {
    /// One voice heard so far.
    public struct Voice: Sendable, Equatable {
        /// The sum of its windows' unit embeddings: its direction is the voice, to compare with voiceprints.
        public fileprivate(set) var embedding: [Float]
        /// Seconds of speech heard from it, each moment counted at most once however many windows cover it.
        public fileprivate(set) var speech: TimeInterval
    }

    static let kept: TimeInterval = 300
    static let leastToStart: TimeInterval = 1

    let joinWithin: Double

    /// The voices heard so far, in the order they were first heard.
    public private(set) var voices: [Voice] = []
    /// The windows taken so far.
    public private(set) var windows = 0
    private var spans: [SpeakerSpan] = []
    private var heardUntil = 0.0
    private var windowSeconds = 0.0

    /// No voices yet.
    public init() {
        self.init(joinWithin: 0.4)
    }

    init(joinWithin: Double) {
        self.joinWithin = joinWithin
    }

    /// The voice whose spans cover most of the time from `start` to `end`, the first heard on a tie; nil when no voice covers any of it.
    public func voice(from start: TimeInterval, to end: TimeInterval) -> Int? {
        SpeakerSpan.speaker(from: start, to: end, in: spans, of: voices.count)
    }

    // ADR 0016 D25
    /// Whether every window over the time up to `end` has run, so no window still to come covers any of it.
    public func hasHeard(through end: TimeInterval) -> Bool {
        windows > 0 && heardUntil >= end + windowSeconds
    }

    mutating func take(_ window: WindowAnalysis) {
        let mask = window.mask
        let duration = window.frameDuration
        var taken: Set<Int> = []
        let heard = window.voices
            .compactMap { voice -> (local: Int, unit: [Float], active: Int)? in
                let bit = UInt8(1) << voice.speaker
                let active = mask.count(where: { $0 & bit != 0 })
                guard active > 0, let unit = Self.unit(voice.embedding) else { return nil }
                return (voice.speaker, unit, active)
            }
            .sorted { ($1.active, $0.local) < ($0.active, $1.local) }
        for voice in heard {
            let seconds = Double(voice.active) * duration
            guard let index = place(voice.unit, long: seconds, avoiding: taken) else { continue }
            taken.insert(index)
            let bit = UInt8(1) << voice.local
            var run: Int?
            for frame in 0...mask.count {
                if frame < mask.count, mask[frame] & bit != 0 {
                    run = run ?? frame
                } else if let first = run {
                    let start = window.offset + Double(first) * duration
                    let end = window.offset + Double(frame) * duration
                    spans.append(SpeakerSpan(start: start, end: end, speaker: index))
                    voices[index].speech += max(0, end - max(start, heardUntil))
                    run = nil
                }
            }
        }
        windowSeconds = Double(mask.count) * duration
        heardUntil = max(heardUntil, window.offset + windowSeconds)
        spans.removeAll { $0.end < heardUntil - Self.kept }
        windows += 1
    }

    private mutating func place(
        _ unit: [Float], long seconds: TimeInterval, avoiding taken: Set<Int>
    ) -> Int? {
        var nearest: (index: Int, distance: Double)?
        for index in voices.indices where !taken.contains(index) {
            guard let distance = VoiceprintMatch.distance(unit, voices[index].embedding) else {
                continue
            }
            if distance < nearest?.distance ?? .infinity { nearest = (index, distance) }
        }
        if let nearest, nearest.distance <= joinWithin {
            for dimension in unit.indices {
                voices[nearest.index].embedding[dimension] += unit[dimension]
            }
            return nearest.index
        }
        guard seconds >= Self.leastToStart else { return nil }
        voices.append(Voice(embedding: unit, speech: 0))
        return voices.count - 1
    }

    private static func unit(_ vector: [Float]) -> [Float]? {
        let norm = vector.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        guard norm.isFinite, norm > 0 else { return nil }
        return vector.map { $0 / norm }
    }
}
