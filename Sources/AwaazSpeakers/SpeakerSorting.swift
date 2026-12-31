import Foundation

/// The voices in one call: who spoke when, how long each spoke, and what each sounds like.
public struct SpeakerSorting: Equatable, Sendable {
    /// Who spoke when, in order of start; speakers are numbered in order of first speech.
    public let spans: [SpeakerSpan]
    /// Seconds of speech per speaker.
    public let speech: [TimeInterval]
    /// Each speaker's voice embedding, to match against voiceprints.
    public let centroids: [[Float]]

    /// A sorting from its parts, speaker by speaker in `speech` and `centroids`.
    public init(spans: [SpeakerSpan], speech: [TimeInterval], centroids: [[Float]]) {
        self.spans = spans
        self.speech = speech
        self.centroids = centroids
    }

    /// The number of voices heard.
    public var speakers: Int { speech.count }

    // ADR 0016 D15
    /// The speaker whose voice covers most of the time from `start` to `end`, the first-numbered on a tie; nil when no voice covers any of it.
    public func speaker(from start: TimeInterval, to end: TimeInterval) -> Int? {
        SpeakerSpan.speaker(from: start, to: end, in: spans, of: speakers)
    }

    // ADR 0016 D7
    init(_ heard: [SpeakerSpan], centroids: [Int: [Float]], until end: TimeInterval) {
        let clipped = heard.map {
            SpeakerSpan(start: max(0, $0.start), end: min(end, $0.end), speaker: $0.speaker)
        }
        .filter { $0.end > $0.start }.sorted(by: SpeakerSpan.startsBefore)
        var order: [Int] = []
        for span in clipped where !order.contains(span.speaker) { order.append(span.speaker) }
        var speech = [TimeInterval](repeating: 0, count: order.count)
        let spans = clipped.map { span in
            let speaker = order.firstIndex(of: span.speaker) ?? 0
            speech[speaker] = speech[speaker] + span.end - span.start
            return SpeakerSpan(start: span.start, end: span.end, speaker: speaker)
        }
        self.init(spans: spans, speech: speech, centroids: order.map { centroids[$0] ?? [] })
    }
}

/// One stretch of one voice, in seconds from the call's start.
public struct SpeakerSpan: Equatable, Sendable {
    /// When the voice starts.
    public let start: TimeInterval
    /// When the voice stops.
    public let end: TimeInterval
    /// The speaker's number in the sorting.
    public let speaker: Int

    /// A span of `speaker` from `start` to `end`.
    public init(start: TimeInterval, end: TimeInterval, speaker: Int) {
        self.start = start
        self.end = end
        self.speaker = speaker
    }

    // ADR 0016 D7
    static func startsBefore(_ lhs: SpeakerSpan, _ rhs: SpeakerSpan) -> Bool {
        (lhs.start, lhs.end, "\(lhs.speaker + 1)") < (rhs.start, rhs.end, "\(rhs.speaker + 1)")
    }

    static func speaker(
        from start: TimeInterval, to end: TimeInterval, in spans: [SpeakerSpan], of speakers: Int
    ) -> Int? {
        var covered = [TimeInterval](repeating: 0, count: speakers)
        for span in spans where span.start < end && span.end > start {
            covered[span.speaker] += min(span.end, end) - max(span.start, start)
        }
        guard let most = covered.max(), most > 0 else { return nil }
        return covered.firstIndex(of: most)
    }
}
