// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Core/OfflineDiarizerTypes.swift,
// Sources/FluidAudio/Diarizer/Core/DiarizerTypes.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

enum OfflineDiarizationError: Error {
    case modelNotLoaded(String)
    case processingFailed(String)
}

/// Settings tuned to pyannote's community-1 pipeline.
// ADR 0016 D2
struct OfflineDiarizerConfig: Sendable {
    let samplesPerWindow = 160_000
    let samplesPerStep = 32_000
    /// The distance, on embeddings of length one, where the first clustering stops merging: a
    /// larger one hears fewer speakers.
    var clusteringThreshold = 0.6
    /// VBx's warm start: Fa sets precision, Fb recall.
    // ADR 0016 D31
    var Fa = 0.15
    var Fb = 0.8
    var minSegmentDuration = 1.0

    static let `default` = OfflineDiarizerConfig()
}

struct TimedSpeakerSegment: Sendable {
    let speakerId: String
    let startTimeSeconds: Float
    var endTimeSeconds: Float

    /// By start, then end, then speaker as text (S10 before S2).
    static func startsBefore(_ lhs: TimedSpeakerSegment, _ rhs: TimedSpeakerSegment) -> Bool {
        (lhs.startTimeSeconds, lhs.endTimeSeconds, lhs.speakerId)
            < (rhs.startTimeSeconds, rhs.endTimeSeconds, rhs.speakerId)
    }
}

struct DiarizationResult: Sendable {
    let segments: [TimedSpeakerSegment]
    var speakerDatabase: [String: [Float]] = [:]
}
