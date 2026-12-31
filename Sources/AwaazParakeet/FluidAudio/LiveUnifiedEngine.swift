// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/StreamingUnifiedAsrManager.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: renamed from
// StreamingUnifiedAsrManager, with several streams on the loaded models and the peek the live
// preview needs.

@preconcurrency import CoreML
import Foundation

/// One stream the engine hears: the dictation take, or a meeting track's preview.
enum LiveStream: Hashable, Sendable {
    case take
    case preview(track: Int)
}

/// Streams Parakeet Unified 0.6B. Its encoder keeps nothing between runs: each hears a window of
/// history, one chunk and its look-ahead, so only the decoder's state and the text last.
// ADR 0002 D189
actor LiveUnifiedEngine {
    private struct Stream {
        /// The audio from the stream's sample `firstSample` on, older audio dropped.
        var samples: [Float] = []
        var firstSample = 0
        var windower: UnifiedStreamingWindower
        // ADR 0002 D189
        var decoder: UnifiedRnntDecoder.Snapshot?
        var transcript = ""
        /// The tokens since `consumeTokenTimings()`.
        var timings: [RollingPass.Token] = []
        // ADR 0002 D119
        let generation: Int
    }

    private let config: UnifiedConfig
    private var models: UnifiedModels?
    private var streams: [LiveStream: Stream] = [:]
    private var generation = 0
    // ADR 0002 D190
    private var running = false
    private var waiting: [(stream: LiveStream, turn: CheckedContinuation<Void, Never>)] = []
    private var lastPreview: Int?
    /// Runs as each reset begins, in tests only: they count resets and hold one.
    private let onReset: (@Sendable () async -> Void)?

    init(config: UnifiedConfig) {
        self.config = config
        onReset = nil
    }

    /// An engine on `encoder`, and `decoder` when given, for tests of the windows it runs.
    init(
        config: UnifiedConfig, encoder: any WindowEncoding, decoder: (any WindowDecoding)? = nil,
        vocab: URL, onReset: (@Sendable () async -> Void)? = nil
    ) throws {
        self.config = config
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

    func appendAudio(_ samples: [Float], to stream: LiveStream = .take) {
        _ = generation(of: stream)
        streams[stream]?.samples += samples
    }

    /// Hears every window the audio so far fills.
    func processBufferedAudio(of stream: LiveStream = .take) async throws {
        try await processWindows(of: stream, isFinal: false)
    }

    /// Hears the audio left and returns the whole transcript.
    func finish(of stream: LiveStream = .take) async throws -> String {
        let generation = generation(of: stream)
        try await processWindows(of: stream, isFinal: true)
        guard isCurrent(generation, of: stream) else { throw CancellationError() }
        return getPartialTranscript(of: stream)
    }

    func getPartialTranscript(of stream: LiveStream = .take) -> String {
        (streams[stream]?.transcript ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// The tokens heard since the last call. The last one's end is a guess, one frame on.
    func consumeTokenTimings(of stream: LiveStream = .take) -> [RollingPass.Token] {
        defer { streams[stream]?.timings = [] }
        return streams[stream]?.timings ?? []
    }

    /// `stream`'s generation, beginning the stream when it has none.
    private func generation(of stream: LiveStream) -> Int {
        streams[stream]?.generation ?? begin(stream)
    }

    // ADR 0002 D119
    @discardableResult
    private func begin(_ stream: LiveStream) -> Int {
        generation += 1
        streams[stream] = Stream(
            windower: UnifiedStreamingWindower(config: config), generation: generation)
        return generation
    }

    // ADR 0002 D119
    private func isCurrent(_ generation: Int, of stream: LiveStream) -> Bool {
        streams[stream]?.generation == generation
    }

    /// The encoder runs waiting for their turn, for tests.
    var waitingRuns: Int { waiting.count }

    func reset(_ stream: LiveStream = .take) async {
        await onReset?()
        begin(stream)
    }

    private func processWindows(of stream: LiveStream, isFinal: Bool) async throws {
        guard let models else { throw ASRError.notInitialized }
        let generation = generation(of: stream)
        var holding = false
        defer { if holding { passTurn() } }
        while isCurrent(generation, of: stream), let plan = nextWindow(of: stream, isFinal: isFinal)
        {
            // ADR 0002 D190
            if !holding {
                await takeTurn(for: stream)
                holding = true
            }
            guard isCurrent(generation, of: stream) else { return }
            try await process(plan, of: stream, generation: generation, on: models)
            if stream != .take {
                passTurn()
                holding = false
            }
        }
    }

    private func nextWindow(
        of stream: LiveStream, isFinal: Bool
    ) -> UnifiedStreamingWindower.WindowPlan? {
        guard let current = streams[stream] else { return nil }
        return streams[stream]?.windower.nextWindow(
            totalSamples: current.firstSample + current.samples.count, isFinal: isFinal)
    }

    // ADR 0002 D190
    private func takeTurn(for stream: LiveStream) async {
        if running {
            await withCheckedContinuation { waiting.append((stream, $0)) }
        } else {
            running = true
        }
        if case .preview(let track) = stream { lastPreview = track }
    }

    // ADR 0002 D190
    private func passTurn() {
        let next =
            waiting.firstIndex { $0.stream == .take }
            ?? waiting.firstIndex { $0.stream != .preview(track: lastPreview ?? -1) }
            ?? waiting.indices.first
        guard let next else {
            running = false
            return
        }
        waiting.remove(at: next).turn.resume()
    }

    // ADR 0002 D189
    private static func decode(
        _ encoded: MLMultiArray, frames: Range<Int>, from first: Int,
        as saved: UnifiedRnntDecoder.Snapshot?, on decoder: any WindowDecoding
    ) throws -> [UnifiedRnntDecoder.Emission] {
        if let saved { decoder.restore(saved) } else { try decoder.reset() }
        return try decoder.decode(encoded: encoded, frameRange: frames, globalFrameOffset: first)
    }

    private static func audio(
        of plan: UnifiedStreamingWindower.WindowPlan, in stream: Stream
    ) throws -> [Float] {
        let start = plan.samples.lowerBound - stream.firstSample
        guard start >= 0, start + plan.samples.count <= stream.samples.count else {
            throw ASRError.processingFailed("Streaming window out of range")
        }
        return Array(stream.samples[start..<(start + plan.samples.count)])
    }

    /// The tokens the audio so far holds past the transcript, decoded with no look-ahead: what
    /// `finish` would add were the take to end now. One more encoder run, which changes nothing.
    func peek(of stream: LiveStream = .take) async throws -> [RollingPass.Token] {
        guard let models, let decoder = models.decoder else { throw ASRError.notInitialized }
        // ADR 0002 D190
        await takeTurn(for: stream)
        defer { passTurn() }
        guard let current = streams[stream] else { return [] }
        var windower = current.windower
        guard
            let plan = windower.nextWindow(
                totalSamples: current.firstSample + current.samples.count, isFinal: true)
        else { return [] }
        let (encoded, frames) = try await models.encode(
            Self.audio(of: plan, in: current))
        guard let range = windower.decodeRange(encoderLength: frames, plan: plan) else { return [] }
        let emissions = try Self.decode(
            encoded, frames: range, from: plan.startFrame, as: streams[stream]?.decoder, on: decoder
        )
        var timings: [RollingPass.Token] = []
        Tokenizer.append(emissions, to: &timings, in: models.vocabulary)
        return timings
    }

    private func process(
        _ plan: UnifiedStreamingWindower.WindowPlan, of stream: LiveStream, generation: Int,
        on models: UnifiedModels
    ) async throws {
        guard let audio = try streams[stream].map({ try Self.audio(of: plan, in: $0) }) else {
            return
        }
        let (encoded, frames) = try await models.encode(audio)
        // ADR 0002 D119
        guard isCurrent(generation, of: stream), var current = streams.removeValue(forKey: stream)
        else { return }
        defer { streams[stream] = current }
        let old = current.windower.consumedSamples - config.windowSamples - current.firstSample
        if old > 0 {
            current.samples.removeFirst(old)
            current.firstSample += old
        }
        guard let range = current.windower.decodeRange(encoderLength: frames, plan: plan),
            let decoder = models.decoder
        else { return }
        let emissions = try Self.decode(
            encoded, frames: range, from: plan.startFrame, as: current.decoder, on: decoder)
        current.decoder = decoder.snapshot()
        let heard = current.timings.count
        Tokenizer.append(emissions, to: &current.timings, in: models.vocabulary)
        current.transcript += current.timings[heard...].map(\.text).joined()
    }
}
