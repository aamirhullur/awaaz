// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedAsrManager.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: renamed from
// UnifiedAsrManager, hearing one window at a time and only with timings.

import Foundation

/// What hears a stretch of a take whole: the loaded models, or a fake in tests.
protocol WholeTakeHearing: Sendable {
    func transcribeWithTimings(_ samples: [Float]) async throws -> [RollingPass.Token]
}

/// Parakeet Unified's full-attention offline encoder, which hears 15 s at once (1.82% of words
/// wrong to the streaming encoder's 2.15% on LibriSpeech test-clean).
actor WholeUnifiedEngine: WholeTakeHearing {
    /// The encoder's fixed input, 15 s; only its whole frames are decoded (`RollingPass.windowSamples`).
    static let windowSamples = 15 * UnifiedConfig.sampleRate

    private var models: UnifiedModels?

    func loadModels(from directory: URL) async throws {
        models = try await UnifiedModels.load(
            encoder: directory.appendingPathComponent(UnifiedModels.offlineEncoderFile),
            windowSamples: Self.windowSamples, from: directory)
    }

    // ADR 0002 D162
    /// The tokens of at most `RollingPass.windowSamples` of 16 kHz mono audio, each with when it was
    /// emitted, which can be a little after it was spoken. A pause stays a gap between two tokens.
    func transcribeWithTimings(_ samples: [Float]) async throws -> [RollingPass.Token] {
        guard let models, let decoder = models.decoder else { throw ASRError.notInitialized }
        guard samples.count <= RollingPass.windowSamples else {
            throw ASRError.processingFailed("Unified whole-take pass heard more than one window")
        }
        guard !samples.isEmpty else { return [] }
        let (encoded, frames) = try await models.encode(samples)
        try decoder.reset()
        let emissions = try decoder.decode(
            encoded: encoded, frameRange: 0..<frames, globalFrameOffset: 0)
        var timings: [RollingPass.Token] = []
        Tokenizer.append(
            ChunkProcessor.collapseSeamWordDuplicates(emissions, vocabulary: models.vocabulary),
            to: &timings, in: models.vocabulary)
        Tokenizer.endLast(
            of: &timings, by: Double(samples.count) / Double(UnifiedConfig.sampleRate))
        return timings
    }
}
