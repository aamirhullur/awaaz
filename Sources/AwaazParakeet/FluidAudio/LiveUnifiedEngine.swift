// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/StreamingUnifiedAsrManager.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.
// Awaaz renames StreamingUnifiedAsrManager and adds the peek its live preview needs.

import AVFoundation
@preconcurrency import CoreML
import Foundation
import os  // Awaaz: for the module's log

/// Awaaz: what runs the streaming encoder over one window: the loaded model, or a fake in tests.
protocol WindowEncoding {
    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider
}

extension MLModel: WindowEncoding {}

/// Awaaz: what decodes a window's encoder frames: the loaded RNNT decoder, or a fake in tests.
protocol WindowDecoding: AnyObject {
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission]
    func snapshot() -> UnifiedRnntDecoder.Snapshot
    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot)
    func reset() throws
}

extension UnifiedRnntDecoder: WindowDecoding {}

/// Awaaz: one stream the engine hears: the dictation take, or a meeting track's preview.
enum LiveStream: Hashable, Sendable {
    case take
    case preview(track: Int)
}

/// Streaming ASR manager for Parakeet Unified 0.6B (FastConformer-RNNT).
///
/// Unlike the cache-aware engines (EOU, Nemotron), the unified model's encoder
/// is stateless: each step re-encodes a `[left | chunk | right]` audio window
/// whose chunked attention mask was baked in at conversion time. Only the
/// RNNT decoder LSTM state and the last emitted token persist across chunks,
/// so the streamed transcript matches the model's offline output closely
/// (word-for-word on validation audio).
///
/// Default context [70, 13, 13] encoder frames = 5.6 s left / 1.04 s chunk /
/// 1.04 s right → 2.08 s theoretical latency.
// ADR 0002 D189
actor LiveUnifiedEngine {
    // Awaaz: logs to the module's log; FluidAudio's AppLogger is not copied.
    private let logger = Log.parakeet

    // Models
    private var encoder: (any WindowEncoding)?
    private var decoder: MLModel?
    private var jointDecision: MLModel?

    // Log-mel features are computed natively in Swift (`AudioMelSpectrogram` +
    // NeMo per_feature normalization); the model ships no CoreML preprocessor.
    // WER-equivalent to the original traced preprocessor on test-clean, ~17-21%
    // faster, and avoids the forced-CPU RangeDim mel stage.
    private var swiftMel: UnifiedMelExtractor?

    // Components
    private let audioConverter = AudioConverter()
    private var tokenizer: Tokenizer?

    public let config: UnifiedConfig
    public let encoderPrecision: UnifiedEncoderPrecision

    // Awaaz: one stream's state, apart from the loaded models every stream shares.
    private struct Stream {
        // Rolling audio storage. `samples[0]` corresponds to global sample index
        // `samplesGlobalStart`; audio older than one window behind the consumed
        // position is trimmed.
        var samples: [Float] = []
        var samplesGlobalStart: Int = 0
        var windower: UnifiedStreamingWindower
        // ADR 0002 D189
        var decoder: UnifiedRnntDecoder.Snapshot?

        // Accumulated token IDs and the incrementally built transcript.
        // The transcript is appended per chunk instead of re-decoding the full
        // token history (which would be O(n^2) over a long session — this
        // engine is intended to run for hours).
        var accumulatedTokenIds: [Int] = []
        var transcriptCache: String = ""
        // Per-token timings (start/end in seconds) since the last `consumeTokenTimings()`.
        // The greedy RNNT decoder already reports each emission's global encoder frame;
        // surfacing it lets downstream consumers do word→speaker attribution without
        // re-decoding. RNNT tokens are emitted AT a frame (no intrinsic duration), so
        // each token's `endTime` is back-filled to the next token's start; the frontier
        // token gets a provisional one-frame end until the next emission arrives.
        // Drained by `consumeTokenTimings()` so it stays bounded over hour-long streams.
        var pendingTokenTimings: [TokenTiming] = []
        var processedChunks: Int = 0
        // ADR 0002 D119
        let generation: Int
    }

    private var streams: [LiveStream: Stream] = [:]
    private var generation = 0

    // Greedy RNNT loop; its LSTM state persists across chunks.
    private var rnntDecoder: (any WindowDecoding)?

    private var partialCallback: (@Sendable (String) -> Void)?

    // ADR 0002 D190
    private var running = false
    private var waiting: [(stream: LiveStream, turn: CheckedContinuation<Void, Never>)] = []
    private var lastPreview: Int?
    /// Awaaz: whether the windows run without a decoder, as only the test engine's do; the
    /// loaded engine refuses to run them until its decoder is there.
    private let encoderOnly: Bool
    /// Awaaz: runs as each reset begins, in tests only: they count resets and hold one.
    private let onReset: (@Sendable () async -> Void)?

    // Awaaz: no vocabulary boosting, so none of its retained audio, timings or rescored text.

    public private(set) var mlConfiguration: MLModelConfiguration

    public init(
        configuration: MLModelConfiguration? = nil,
        config: UnifiedConfig = UnifiedConfig(),
        encoderPrecision: UnifiedEncoderPrecision = .int8
    ) {
        self.mlConfiguration = configuration ?? MLModelConfigurationUtils.defaultConfiguration()
        self.config = config
        self.encoderPrecision = encoderPrecision
        self.encoderOnly = false
        self.onReset = nil
    }

    /// Awaaz: an engine on `encoder`, and `decoder` when given, with no loaded models, for tests
    /// of the windows it runs; `onReset` runs as each reset begins.
    init(
        config: UnifiedConfig, encoder: any WindowEncoding, decoder: (any WindowDecoding)? = nil,
        vocab: URL, onReset: (@Sendable () async -> Void)? = nil
    ) throws {
        self.mlConfiguration = MLModelConfigurationUtils.defaultConfiguration()
        self.config = config
        self.encoderPrecision = .int8
        self.encoderOnly = true
        self.onReset = onReset
        self.encoder = encoder
        self.rnntDecoder = decoder
        self.tokenizer = try Tokenizer(vocabPath: vocab)
        self.swiftMel = UnifiedMelExtractor(
            windowSamples: config.windowSamples, nMels: config.melFeatures)
    }

    // MARK: - Loading

    /// Load models from a directory containing the parakeet_unified_* bundles and vocab.json.
    public func loadModels(from directory: URL) async throws {
        logger.info("Loading Parakeet Unified CoreML models from \(directory.path)...")

        let names = ModelNames.ParakeetUnified.self
        // Decoder/joint run tiny per-token steps that stay on CPU; only the
        // encoder benefits from ANE/GPU. Mel is computed in Swift (no CoreML
        // preprocessor bundle).
        let cpuConfig = MLModelConfiguration()
        cpuConfig.computeUnits = .cpuOnly
        // int8 encoders must not route to the GPU: under `.all` CoreML sends
        // the quantized ops to MPSGraph, which fails its MLIR pass and
        // aborts ("MPSGraphExecutable.mm: Error: MLIR pass manager failed").
        // Coerce the known-bad int8 default to CPU+ANE; fp16 runs fine on the
        // GPU, so its `.all` choice is left untouched.
        var encoderConfig: MLModelConfiguration
        if encoderPrecision == .int8, mlConfiguration.computeUnits == .all {
            encoderConfig = MLModelConfiguration()
            encoderConfig.computeUnits = .cpuAndNeuralEngine
        } else {
            encoderConfig = mlConfiguration
        }
        // Awaaz: the latency's encoder is its own file, or a function of the offline encoder's
        // file, which then holds the weights both share once (`streamingEncoder(in:)`).
        guard
            let streaming = Self.streamingEncoder(
                in: directory, contextSuffix: config.contextSuffix)
        else { throw CocoaError(.fileReadNoSuchFile) }
        if let function = streaming.function {
            let configured = encoderConfig.copy() as! MLModelConfiguration
            configured.functionName = function
            encoderConfig = configured
        }
        do {
            self.encoder = try await MLModel.load(
                contentsOf: streaming.url, configuration: encoderConfig)
        } catch {
            if encoderPrecision == .int8 {
                // On A16 the int8 encoder fails to build an execution plan on
                // every compute unit, even .cpuOnly, from an intact download
                // (issue #828) — indistinguishable from a corrupt cache in
                // CoreML's error text, so name the escape hatch here.
                logger.error(
                    "int8 unified encoder failed to load. On some A-series chips (A16 verified) it cannot build an execution plan on any compute unit even from an intact download — retry with encoderPrecision: .fp16 (issue #828). Underlying error: \(error.localizedDescription)"
                )
            }
            throw error
        }
        self.decoder = try await MLModel.load(
            contentsOf: directory.appendingPathComponent(names.decoderFile),
            configuration: cpuConfig
        )
        self.jointDecision = try await MLModel.load(
            contentsOf: directory.appendingPathComponent(names.jointDecisionFile),
            configuration: cpuConfig
        )
        self.tokenizer = try Tokenizer(vocabPath: directory.appendingPathComponent(names.vocab))
        self.rnntDecoder = try UnifiedRnntDecoder(
            decoderModel: decoder!, jointDecisionModel: jointDecision!, config: config
        )
        self.swiftMel = UnifiedMelExtractor(
            windowSamples: config.windowSamples, nMels: config.melFeatures)

        logger.info("Parakeet Unified models loaded (latency \(self.config.latencyMs)ms).")
    }

    /// Awaaz: the int8 streaming encoder for `contextSuffix` in `directory`: its own file when
    /// the folder has one, else the function `streaming_<suffix>` of the offline encoder's file,
    /// when that file carries it (the shared file, 601 MB where the two files are 1.13 GB). Nil
    /// when neither holds it.
    nonisolated static func streamingEncoder(
        in directory: URL, contextSuffix: String
    ) -> (url: URL, function: String?)? {
        let names = ModelNames.ParakeetUnified.self
        let own = directory.appendingPathComponent(
            names.streamingEncoderFile(precision: .int8, contextSuffix: contextSuffix))
        if FileManager.default.fileExists(atPath: own.path(percentEncoded: false)) {
            return (own, nil)
        }
        let shared = directory.appendingPathComponent(names.offlineEncoderFile(precision: .int8))
        let function = "streaming_\(contextSuffix)"
        return functions(of: shared).contains(function) ? (shared, function) : nil
    }

    /// Awaaz: the function names a compiled model lists in its metadata.json, empty for a model
    /// with one function or none at `compiled`.
    nonisolated static func functions(of compiled: URL) -> Set<String> {
        guard
            let data = try? Data(contentsOf: compiled.appendingPathComponent("metadata.json")),
            let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
            let functions = entries.first?["functions"] as? [[String: Any]]
        else { return [] }
        return Set(functions.compactMap { $0["name"] as? String })
    }

    // Awaaz: no download from HuggingFace and no vocabulary boosting; Awaaz loads its own
    // copy of the models with `loadModels(from:)`.

    // MARK: - Streaming API

    public func appendAudio(_ buffer: AVAudioPCMBuffer, to stream: LiveStream = .take) throws {
        let converted = try audioConverter.resampleBuffer(buffer)
        _ = generation(of: stream)  // Awaaz
        streams[stream]?.samples.append(contentsOf: converted)
    }

    /// Process as many complete chunks as the buffered audio allows.
    public func processBufferedAudio(of stream: LiveStream = .take) async throws {
        try await processAvailableWindows(of: stream, isFinal: false)
    }

    /// Flush remaining audio and return the final transcript.
    public func finish(of stream: LiveStream = .take) async throws -> String {
        guard tokenizer != nil else { throw ASRError.notInitialized }
        let generation = generation(of: stream)
        try await processAvailableWindows(of: stream, isFinal: true)
        // Awaaz: reset under the flush, the transcript is the next take's.
        guard generation == streams[stream]?.generation else { throw CancellationError() }
        return currentTranscript(of: stream)
    }

    public func getPartialTranscript(of stream: LiveStream = .take) -> String {
        currentTranscript(of: stream)
    }

    /// Returns the per-token timings (start/end in seconds) accumulated since the
    /// previous call and clears them, so the buffer stays bounded over long
    /// streams. Call after `processBufferedAudio()` / `finish()` to drain the
    /// timings for the audio decoded so far. Each `TokenTiming` carries the global
    /// encoder frame the RNNT decoder records per emission, for downstream
    /// word→speaker attribution. The final token of a drained batch may carry a
    /// provisional one-frame `endTime` (the next emission's start is not yet known).
    public func consumeTokenTimings(of stream: LiveStream = .take) -> [TokenTiming] {
        defer { streams[stream]?.pendingTokenTimings.removeAll(keepingCapacity: true) }
        return streams[stream]?.pendingTokenTimings ?? []
    }

    // Awaaz: no `consumeWordTimings`, Awaaz reads the token timings.

    /// Awaaz: `stream`'s generation, beginning the stream when it has none.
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

    /// Awaaz: the encoder runs waiting for their turn, for tests.
    var waitingRuns: Int { waiting.count }

    public func reset(_ stream: LiveStream = .take) async throws {
        await onReset?()  // Awaaz
        begin(stream)
    }

    public func cleanup() async {
        try? await reset()
        streams.removeAll()  // Awaaz
        encoder = nil
        decoder = nil
        jointDecision = nil
        rnntDecoder = nil
        tokenizer = nil
        swiftMel = nil
        logger.info("StreamingUnifiedAsrManager resources cleaned up")
    }

    // MARK: - Pipeline

    private func processAvailableWindows(of stream: LiveStream, isFinal: Bool) async throws {
        // Awaaz: a test engine runs the windows on a fake encoder alone.
        guard swiftMel != nil, encoder != nil,
            encoderOnly || (decoder != nil && jointDecision != nil)
        else {
            throw ASRError.notInitialized
        }

        let generation = generation(of: stream)
        var holding = false
        defer { if holding { passTurn() } }
        while let plan = nextWindow(of: stream, generation: generation, isFinal: isFinal) {
            // ADR 0002 D190
            if !holding {
                await takeTurn(for: stream)
                holding = true
            }
            guard generation == streams[stream]?.generation else { return }
            try await processWindow(
                plan, input: melInput(plan, of: stream), of: stream, generation: generation)
            if stream != .take {
                passTurn()
                holding = false
            }
            // Awaaz: reset meanwhile, the windows left are the next take's.
            guard generation == streams[stream]?.generation else { return }
            trimSamples(of: stream)
        }
    }

    private func nextWindow(
        of stream: LiveStream, generation: Int, isFinal: Bool
    ) -> UnifiedStreamingWindower.WindowPlan? {
        guard let current = streams[stream], current.generation == generation else { return nil }
        return streams[stream]?.windower.nextWindow(
            totalSamples: current.samplesGlobalStart + current.samples.count, isFinal: isFinal)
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
    private func decode(
        _ encoded: MLMultiArray, frames range: Range<Int>, from offset: Int,
        as saved: UnifiedRnntDecoder.Snapshot?, on rnntDecoder: any WindowDecoding
    ) throws -> [UnifiedRnntDecoder.Emission] {
        if let saved { rnntDecoder.restore(saved) } else { try rnntDecoder.reset() }
        return try rnntDecoder.decode(
            encoded: encoded, frameRange: range, globalFrameOffset: offset)
    }

    // MARK: - Peek (Awaaz)

    /// The words the audio so far holds past the committed transcript, decoded with no
    /// look-ahead and nothing kept: what `finish` would add were the take to end now. Awaaz
    /// shows them greyed while the committed words, which wait for their look-ahead, catch up.
    /// Runs one extra encoder window over the newest audio; the windower, the decoder state and
    /// the transcript are left exactly as they were.
    func peek(
        of stream: LiveStream = .take
    ) async throws -> (text: String, wordStarts: [Double], confidence: [Float]) {
        guard let swiftMel, let encoder, let rnntDecoder, let tokenizer else {
            throw ASRError.notInitialized
        }
        // ADR 0002 D190
        await takeTurn(for: stream)
        defer { passTurn() }
        guard let current = streams[stream] else { return ("", [], []) }
        var probe = current.windower
        guard
            let plan = probe.nextWindow(
                totalSamples: current.samplesGlobalStart + current.samples.count, isFinal: true)
        else { return ("", [], []) }
        let localStart = plan.bufferStart - current.samplesGlobalStart
        let localEnd = plan.bufferEnd - current.samplesGlobalStart
        guard localStart >= 0, localEnd <= current.samples.count, localEnd > localStart else {
            return ("", [], [])
        }
        let validCount = localEnd - localStart
        var buffer = [Float](repeating: 0, count: config.windowSamples)
        current.samples.withUnsafeBufferPointer { src in
            buffer.withUnsafeMutableBufferPointer { dst in
                dst.baseAddress!.update(from: src.baseAddress! + localStart, count: validCount)
            }
        }
        let (mel, melLength) = try swiftMel.features(window: buffer, validCount: validCount)
        let output = try await encoder.prediction(
            from: UnifiedEncoderFeatureProvider(mel: mel, melLength: melLength))
        guard let encoded = output.featureValue(for: "encoder")?.multiArrayValue,
            let encodedLength = output.featureValue(for: "encoder_length")?.multiArrayValue
        else { return ("", [], []) }
        let encoderLength = min(encodedLength[0].intValue, encoded.shape[2].intValue)
        guard let range = probe.decodeRange(encoderLength: encoderLength, plan: plan) else {
            return ("", [], [])
        }
        let emissions = try decode(
            encoded, frames: range, from: plan.bufferStartFrame, as: streams[stream]?.decoder,
            on: rnntDecoder)
        let secondsPerFrame = Double(config.frameSamples) / Double(config.sampleRate)
        var text = ""
        var wordStarts: [Double] = []
        var confidence: [Float] = []
        for emission in emissions {
            guard let piece = tokenizer.piece(forId: emission.token) else { continue }
            if piece.hasPrefix("\u{2581}") || confidence.isEmpty {
                if piece.hasPrefix("\u{2581}") {
                    wordStarts.append(Double(emission.frame) * secondsPerFrame)
                }
                confidence.append(emission.prob)
            } else {
                confidence[confidence.count - 1] = min(
                    confidence[confidence.count - 1], emission.prob)
            }
            text += piece.replacingOccurrences(of: "\u{2581}", with: " ")
        }
        return (text, wordStarts, confidence)
    }

    private func melInput(
        _ plan: UnifiedStreamingWindower.WindowPlan, of stream: LiveStream
    ) throws -> UnifiedEncoderFeatureProvider {
        guard let swiftMel = swiftMel, let current = streams[stream] else {
            throw ASRError.notInitialized
        }

        // 1. Assemble the zero-padded encoder window from the rolling buffer.
        let localStart = plan.bufferStart - current.samplesGlobalStart
        let localEnd = plan.bufferEnd - current.samplesGlobalStart
        guard localStart >= 0, localEnd <= current.samples.count else {
            throw ASRError.processingFailed(
                "Streaming window out of range (trimmed too aggressively)")
        }
        let validCount = localEnd - localStart

        // 2. Window → mel (native Swift `AudioMelSpectrogram` + per_feature norm).
        var buffer = [Float](repeating: 0, count: config.windowSamples)
        current.samples.withUnsafeBufferPointer { src in
            buffer.withUnsafeMutableBufferPointer { dst in
                dst.baseAddress!.update(from: src.baseAddress! + localStart, count: validCount)
            }
        }
        let (mel, melLength) = try swiftMel.features(window: buffer, validCount: validCount)
        return UnifiedEncoderFeatureProvider(mel: mel, melLength: melLength)
    }

    private func processWindow(
        _ plan: UnifiedStreamingWindower.WindowPlan, input: UnifiedEncoderFeatureProvider,
        of stream: LiveStream, generation: Int
    ) async throws {
        guard let encoder = encoder else { throw ASRError.notInitialized }

        // 3. Streaming encoder (chunked attention mask baked in)
        let encoderOutput = try await encoder.prediction(from: input)
        // Awaaz: reset while the encoder ran, this window is the last take's.
        guard streams[stream]?.generation == generation,
            var current = streams.removeValue(forKey: stream)
        else { return }
        defer { streams[stream] = current }
        guard let encoded = encoderOutput.featureValue(for: "encoder")?.multiArrayValue,
            let encodedLength = encoderOutput.featureValue(for: "encoder_length")?.multiArrayValue
        else {
            throw ASRError.processingFailed("Unified encoder failed to produce output")
        }

        // 4. Greedy RNNT decode over the new frames only.
        let encoderLength = min(encodedLength[0].intValue, encoded.shape[2].intValue)
        guard let range = current.windower.decodeRange(encoderLength: encoderLength, plan: plan),
            let rnntDecoder = rnntDecoder
        else {
            current.processedChunks += 1
            return
        }
        let emissions = try decode(
            encoded, frames: range, from: plan.bufferStartFrame, as: current.decoder,
            on: rnntDecoder)
        current.decoder = rnntDecoder.snapshot()
        current.accumulatedTokenIds.append(contentsOf: emissions.map(\.token))
        if let tokenizer = tokenizer {
            let secondsPerFrame = Double(config.frameSamples) / Double(config.sampleRate)
            for emission in emissions {
                guard let piece = tokenizer.piece(forId: emission.token) else { continue }
                let text = piece.replacingOccurrences(of: "\u{2581}", with: " ")
                let start = Double(emission.frame) * secondsPerFrame
                // RNNT tokens have no intrinsic duration — back-fill the previous
                // token's end to this token's start so durations reflect real gaps.
                if let last = current.pendingTokenTimings.indices.last,
                    current.pendingTokenTimings[last].endTime > start
                {
                    let prev = current.pendingTokenTimings[last]
                    current.pendingTokenTimings[last] = TokenTiming(
                        token: prev.token, tokenId: prev.tokenId,
                        startTime: prev.startTime, endTime: max(prev.startTime, start),
                        confidence: prev.confidence
                    )
                }
                // Frontier token: provisional one-frame end until the next emission.
                let timing = TokenTiming(
                    token: text,
                    tokenId: emission.token,
                    startTime: start,
                    endTime: start + secondsPerFrame,
                    confidence: emission.prob
                )
                current.pendingTokenTimings.append(timing)
                current.transcriptCache += text
            }
        }
        current.processedChunks += 1

        if !emissions.isEmpty, let callback = partialCallback {
            callback(current.transcriptCache.trimmingCharacters(in: .whitespaces))
        }
    }

    private func currentTranscript(of stream: LiveStream) -> String {
        // Awaaz: no rescored prefix, the transcript is the cache.
        (streams[stream]?.transcriptCache ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// Drop audio that can no longer appear in any future window.
    private func trimSamples(of stream: LiveStream) {
        guard var current = streams.removeValue(forKey: stream) else { return }
        defer { streams[stream] = current }
        let keepFrom = current.windower.consumedSamples - config.windowSamples
        guard keepFrom > current.samplesGlobalStart else { return }
        let dropCount = keepFrom - current.samplesGlobalStart
        guard dropCount > 0, dropCount <= current.samples.count else { return }
        current.samples.removeFirst(dropCount)
        current.samplesGlobalStart = keepFrom
    }
}
