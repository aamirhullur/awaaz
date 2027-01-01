// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/StreamingUnifiedAsrManager.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: renamed from
// StreamingUnifiedAsrManager, with the peek the live preview needs.

@preconcurrency import CoreML
import Foundation

/// Streams Parakeet Unified 0.6B. Its encoder keeps nothing between runs: each hears a window of
/// history, one chunk and its look-ahead, so only the decoder's state and the text last.
actor LiveUnifiedEngine {
    private struct Stream {
        /// The audio from the stream's sample `firstSample` on, older audio dropped.
        var samples: [Float] = []
        var firstSample = 0
        var windower: UnifiedStreamingWindower
        // ADR 0002 D189
        var decoder: UnifiedRnntDecoder.State?
        var transcript = ""
        /// The tokens since `consumeTokenTimings()`.
        var timings: [RollingPass.Token] = []

        mutating func nextWindow(isFinal: Bool) -> UnifiedStreamingWindower.WindowPlan? {
            windower.nextWindow(totalSamples: firstSample + samples.count, isFinal: isFinal)
        }

        func audio(of plan: UnifiedStreamingWindower.WindowPlan) throws -> [Float] {
            let start = plan.samples.lowerBound - firstSample
            guard start >= 0, start + plan.samples.count <= samples.count else {
                throw ASRError.processingFailed("Streaming window out of range")
            }
            return Array(samples[start..<(start + plan.samples.count)])
        }
    }

    private let config: UnifiedConfig
    private var models: UnifiedModels?
    private var stream: Stream
    // ADR 0002 D119
    private var generation = 0
    // ADR 0002 D190
    private var running = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Runs as each reset begins, in tests only: they count resets and hold one.
    private let onReset: (@Sendable () async -> Void)?

    init(config: UnifiedConfig) {
        self.config = config
        stream = Stream(windower: UnifiedStreamingWindower(config: config))
        onReset = nil
    }

    /// An engine on `encoder`, and `decoder` when given, for tests of the windows it runs.
    init(
        config: UnifiedConfig, encoder: any WindowEncoding, decoder: (any WindowDecoding)? = nil,
        vocab: URL, onReset: (@Sendable () async -> Void)? = nil
    ) throws {
        self.config = config
        stream = Stream(windower: UnifiedStreamingWindower(config: config))
        self.onReset = onReset
        models = UnifiedModels(
            encoder: encoder, decoder: decoder, vocabulary: try Tokenizer.vocabulary(at: vocab),
            mel: UnifiedMelExtractor(windowSamples: config.windowSamples))
    }

    func loadModels(from directory: URL) async throws {
        guard
            let encoder = Self.streamingEncoder(in: directory, contextSuffix: config.contextSuffix)
        else { throw CocoaError(.fileReadNoSuchFile) }
        models = try await UnifiedModels.load(
            encoder: encoder.url, function: encoder.function, windowSamples: config.windowSamples,
            from: directory)
    }

    /// The streaming encoder for `contextSuffix` in `directory`: its own file when the folder has
    /// one, else the function `streaming_<suffix>` of the offline encoder's file, when that file
    /// carries it (the shared file, 601 MB where the two files are 1.13 GB). Nil when neither does.
    static func streamingEncoder(
        in directory: URL, contextSuffix: String
    ) -> (url: URL, function: String?)? {
        let own = directory.appendingPathComponent(
            "parakeet_unified_encoder_streaming_\(contextSuffix)_int8.mlmodelc")
        if FileManager.default.fileExists(atPath: own.path(percentEncoded: false)) {
            return (own, nil)
        }
        struct Metadata: Decodable {
            struct Function: Decodable { let name: String }
            let functions: [Function]?
        }
        let shared = directory.appendingPathComponent(UnifiedModels.offlineEncoderFile)
        let function = "streaming_\(contextSuffix)"
        guard let data = try? Data(contentsOf: shared.appendingPathComponent("metadata.json")),
            let entries = try? JSONDecoder().decode([Metadata].self, from: data),
            entries.first?.functions?.contains(where: { $0.name == function }) == true
        else { return nil }
        return (shared, function)
    }

    func appendAudio(_ samples: [Float]) {
        stream.samples += samples
    }

    /// Hears every window the audio so far fills.
    func processBufferedAudio() async throws {
        try await processWindows(isFinal: false)
    }

    /// Hears the audio left and returns the whole transcript.
    func finish() async throws -> String {
        let generation = self.generation
        try await processWindows(isFinal: true)
        guard generation == self.generation else { throw CancellationError() }
        return getPartialTranscript()
    }

    func getPartialTranscript() -> String {
        stream.transcript.trimmingCharacters(in: .whitespaces)
    }

    /// The tokens heard since the last call. The last one's end is a guess, one frame on.
    func consumeTokenTimings() -> [RollingPass.Token] {
        defer { stream.timings = [] }
        return stream.timings
    }

    /// The encoder runs waiting for their turn, for tests.
    var waitingRuns: Int { waiting.count }

    // ADR 0002 D119
    func reset() async {
        await onReset?()
        generation += 1
        stream = Stream(windower: UnifiedStreamingWindower(config: config))
    }

    private func processWindows(isFinal: Bool) async throws {
        guard let models else { throw ASRError.notInitialized }
        let generation = self.generation
        var holding = false
        defer { if holding { passTurn() } }
        while generation == self.generation, let plan = stream.nextWindow(isFinal: isFinal) {
            // ADR 0002 D190
            if !holding {
                await takeTurn()
                holding = true
            }
            guard generation == self.generation else { return }
            try await process(plan, generation: generation, on: models)
        }
    }

    // ADR 0002 D190
    private func takeTurn() async {
        if running {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            running = true
        }
    }

    // ADR 0002 D190
    private func passTurn() {
        if waiting.isEmpty {
            running = false
        } else {
            waiting.removeFirst().resume()
        }
    }

    /// The tokens the audio so far holds past the transcript, decoded with no look-ahead: what
    /// `finish` would add were the take to end now. One more encoder run, which changes nothing.
    func peek() async throws -> [RollingPass.Token] {
        guard let models, let decoder = models.decoder else { throw ASRError.notInitialized }
        // ADR 0002 D190
        await takeTurn()
        defer { passTurn() }
        var ahead = stream
        guard let plan = ahead.nextWindow(isFinal: true) else { return [] }
        let (encoded, frames) = try await models.encode(ahead.audio(of: plan))
        guard let range = ahead.windower.decodeRange(encoderLength: frames, plan: plan)
        else { return [] }
        let (emissions, _) = try decoder.decode(
            encoded: encoded, frameRange: range, globalFrameOffset: plan.startFrame,
            from: stream.decoder)
        var timings: [RollingPass.Token] = []
        Tokenizer.append(emissions, to: &timings, in: models.vocabulary)
        return timings
    }

    private func process(
        _ plan: UnifiedStreamingWindower.WindowPlan, generation: Int, on models: UnifiedModels
    ) async throws {
        let (encoded, frames) = try await models.encode(stream.audio(of: plan))
        // ADR 0002 D119
        guard generation == self.generation else { return }
        let old = stream.windower.consumedSamples - config.windowSamples - stream.firstSample
        if old > 0 {
            stream.samples.removeFirst(old)
            stream.firstSample += old
        }
        guard let range = stream.windower.decodeRange(encoderLength: frames, plan: plan),
            let decoder = models.decoder
        else { return }
        let (emissions, state) = try decoder.decode(
            encoded: encoded, frameRange: range, globalFrameOffset: plan.startFrame,
            from: stream.decoder)
        stream.decoder = state
        let heard = stream.timings.count
        Tokenizer.append(emissions, to: &stream.timings, in: models.vocabulary)
        stream.transcript += stream.timings[heard...].map(\.text).joined()
    }
}
