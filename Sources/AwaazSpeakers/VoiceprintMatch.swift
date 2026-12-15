import Foundation

/// What a voice in a call is to the saved voiceprints: a person, maybe a person, or no one known.
public enum VoiceprintMatch: Equatable, Sendable {
    /// Surely the person with this voiceprint, by index.
    case named(Int)
    /// Maybe the person with this voiceprint, by index, at this cosine distance: ask before naming.
    case ask(Int, distance: Double)
    /// Close to no voiceprint.
    case unknown
    /// Too little speech to judge.
    case tooLittleSpeech

    // ADR 0016 D10
    // ADR 0016 D23
    static let nameWithin = 0.20
    static let nameMargin = 0.25
    static let askWithin = 0.65
    /// The least speech a voice is judged on; a voice with less is `tooLittleSpeech`.
    public static let leastSpeech: TimeInterval = 30

    /// Matches a voice with `speech` seconds of speech against one voiceprint per person.
    public static func match(
        _ voice: [Float], speech: TimeInterval, against voiceprints: [[Float]]
    ) -> VoiceprintMatch {
        guard speech >= leastSpeech else { return .tooLittleSpeech }
        let near = voiceprints.indices.compactMap { index in
            distance(voice, voiceprints[index]).map { (index: index, distance: $0) }
        }
        .sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
        guard let best = near.first else { return .unknown }
        let runnerUp = near.dropFirst().first?.distance ?? .infinity
        if best.distance <= nameWithin, runnerUp - best.distance >= nameMargin {
            return .named(best.index)
        }
        return best.distance <= askWithin ? .ask(best.index, distance: best.distance) : .unknown
    }

    // ADR 0016 D23
    /// Matches each voice of one call as `match` does, naming at most one voice by a voiceprint, the nearest, and none by one in `taken`; a voice that loses its name is asked about.
    public static func match(
        _ voices: [(voice: [Float], speech: TimeInterval)], against voiceprints: [[Float]],
        taken: Set<Int> = []
    ) -> [VoiceprintMatch] {
        let found = voices.map { match($0.voice, speech: $0.speech, against: voiceprints) }
        let named = found.indices.compactMap {
            voice -> (voice: Int, index: Int, distance: Double)? in
            guard case .named(let index) = found[voice],
                let distance = Self.distance(voices[voice].voice, voiceprints[index])
            else { return nil }
            return (voice, index, distance)
        }
        var matches = found
        for claim in named {
            let nearer = named.contains {
                $0.index == claim.index && ($0.distance, $0.voice) < (claim.distance, claim.voice)
            }
            if nearer || taken.contains(claim.index) {
                matches[claim.voice] = .ask(claim.index, distance: claim.distance)
            }
        }
        return matches
    }

    /// The voice scaled to length one, nil unless it is finite and nonzero.
    public static func unit(_ voice: [Float]) -> [Float]? {
        let length = voice.reduce(0.0) { $0 + Double($1) * Double($1) }.squareRoot()
        guard length.isFinite, length > 0 else { return nil }
        return voice.map { Float(Double($0) / length) }
    }

    /// One minus the cosine between two voices, nil unless both are finite, nonzero and alike in length.
    public static func distance(_ a: [Float], _ b: [Float]) -> Double? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        var dot = 0.0
        var aa = 0.0
        var bb = 0.0
        for index in a.indices {
            let x = Double(a[index])
            let y = Double(b[index])
            dot += x * y
            aa += x * x
            bb += y * y
        }
        guard dot.isFinite, aa.isFinite, bb.isFinite, aa > 0, bb > 0 else { return nil }
        return 1 - dot / (aa.squareRoot() * bb.squareRoot())
    }
}
