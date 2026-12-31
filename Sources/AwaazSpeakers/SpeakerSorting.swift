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
    init(_ result: DiarizationResult, until end: TimeInterval) {
        let heard = result.segments.compactMap {
            segment -> (id: String, start: Double, end: Double)? in
            let start = max(0, Double(segment.startTimeSeconds))
            let stop = min(end, Double(segment.endTimeSeconds))
            return stop > start ? (segment.speakerId, start, stop) : nil
        }
        .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        var numbers: [String: Int] = [:]
        var spans: [SpeakerSpan] = []
        var speech: [TimeInterval] = []
        var centroids: [[Float]] = []
        for span in heard {
            let speaker = numbers[span.id] ?? speech.count
            if speaker == speech.count {
                numbers[span.id] = speaker
                speech.append(0)
                centroids.append(result.speakerDatabase[span.id] ?? [])
            }
            spans.append(SpeakerSpan(start: span.start, end: span.end, speaker: speaker))
            speech[speaker] = speech[speaker] + span.end - span.start
        }
        self.init(spans: spans, speech: speech, centroids: centroids)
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
