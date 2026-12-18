// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedAsrManager.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import AVFoundation
@preconcurrency import CoreML
import Foundation
import os  // Awaaz: for the module's log

/// Pure chunk-layout math for the unified offline (15 s window) batch path.
///
/// Long audio is split into frame-aligned windows that fit the fixed 15 s
/// encoder export, overlapping by 2 s so adjacent windows can be merged with
/// `ChunkProcessor.mergeChunks` (the same overlap-dedup machinery the TDT
/// pipeline uses).
struct UnifiedBatchLayout {
    let config: UnifiedConfig

    /// Fixed encoder window (15 s @ 16 kHz).
    var windowSamples: Int { 15 * config.sampleRate }
    /// Frame-aligned audio decoded per window.
    var chunkSamples: Int { windowSamples / config.frameSamples * config.frameSamples }
    /// Frame-aligned overlap between adjacent windows (2 s).
    var overlapSamples: Int {
        let requested = 2 * config.sampleRate
        return min(requested, chunkSamples / 2) / config.frameSamples * config.frameSamples
    }
    var strideSamples: Int { chunkSamples - overlapSamples }

    /// Start offsets (frame-aligned) of every window needed to cover `totalSamples`.
    func chunkStarts(totalSamples: Int) -> [Int] {
        guard totalSamples > 0 else { return [] }
        var starts = [0]
        var start = strideSamples
        while start < totalSamples {
            // A window is only needed if it adds samples beyond the previous one.
            if start + overlapSamples < totalSamples {
                starts.append(start)
            }
            start += strideSamples
        }
        return starts
    }
}

/// Awaaz: what hears a stretch of a take whole: the loaded models, or a fake in tests.
protocol WholeTakeHearing: Sendable {
    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings
    // ADR 0013 D452
    func listen(_ samples: [Float]) async throws -> WholeUnifiedEngine.TranscriptionWithTimings
}

extension WholeTakeHearing {
    /// A hearing that keeps nothing for the listen probe hears as it always does.
    func listen(_ samples: [Float]) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        try await transcribeWithTimings(samples)
    }
}

extension WholeUnifiedEngine: WholeTakeHearing {}

/// Offline batch ASR manager for Parakeet Unified 0.6B (FastConformer-RNNT).
///
/// Uses the full-attention 15 s offline encoder (better WER than the chunked
/// streaming export: 1.82% vs 2.15% on LibriSpeech test-clean) and transcribes
/// long audio with overlapping windows: each window is decoded independently
/// with a fresh RNNT state, then adjacent token streams are merged on the 2 s
/// overlap via `ChunkProcessor.mergeChunks` (time-tolerant token matching with
/// SentencePiece word-boundary splicing).
///
/// Awaaz: renamed from UnifiedAsrManager, without the model download, vocabulary boosting,
/// buffer input, reset and the StreamingAsrManager conformance.
actor WholeUnifiedEngine {
    // Awaaz: logs to the module's log; FluidAudio's AppLogger is not copied.
    private let logger = Log.parakeet

    private var encoder: MLModel?
    private var decoder: MLModel?
    private var jointDecision: MLModel?
    private var rnntDecoder: UnifiedRnntDecoder?
    private var tokenizer: Tokenizer?

    // Log-mel features are computed natively in Swift (`AudioMelSpectrogram` +
    // NeMo per_feature normalization); the model ships no CoreML preprocessor.
    private var swiftMel: UnifiedMelExtractor?

    public let config: UnifiedConfig
    public let encoderPrecision: UnifiedEncoderPrecision
    private let layout: UnifiedBatchLayout

    public private(set) var mlConfiguration: MLModelConfiguration

    public init(
        configuration: MLModelConfiguration? = nil,
        config: UnifiedConfig = UnifiedConfig(),
        encoderPrecision: UnifiedEncoderPrecision = .int8
    ) {
        self.mlConfiguration = configuration ?? MLModelConfigurationUtils.defaultConfiguration()
        self.config = config
        self.encoderPrecision = encoderPrecision
        self.layout = UnifiedBatchLayout(config: config)
    }

    // MARK: - Loading

    /// Load models from a directory containing the parakeet_unified_* bundles and vocab.json.
    public func loadModels(from directory: URL) async throws {
        logger.info("Loading Parakeet Unified offline CoreML models from \(directory.path)...")

        let names = ModelNames.ParakeetUnified.self
        // See StreamingUnifiedAsrManager: per-token decoder/joint stay on CPU;
        // only the encoder uses ANE/GPU. Mel is computed in Swift.
        let cpuConfig = MLModelConfiguration()
        cpuConfig.computeUnits = .cpuOnly
        // int8 encoders must not route to the GPU: under `.all` CoreML sends
        // the quantized ops to MPSGraph, which fails its MLIR pass and
        // aborts ("MPSGraphExecutable.mm: Error: MLIR pass manager failed").
        // Coerce the known-bad int8 default to CPU+ANE; fp16 runs fine on the
        // GPU, so its `.all` choice is left untouched.
        let encoderConfig: MLModelConfiguration
        if encoderPrecision == .int8, mlConfiguration.computeUnits == .all {
            encoderConfig = MLModelConfiguration()
            encoderConfig.computeUnits = .cpuAndNeuralEngine
        } else {
            encoderConfig = mlConfiguration
        }
        do {
            self.encoder = try await MLModel.load(
                contentsOf: directory.appendingPathComponent(
                    names.offlineEncoderFile(precision: encoderPrecision)),
                configuration: encoderConfig
            )
        } catch {
            if encoderPrecision == .int8 {
                // Same A-series caveat as the streaming manager (issue #828):
                // the int8 encoder can fail on every compute unit from an
                // intact download; name the fp16 escape hatch here.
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
            windowSamples: layout.windowSamples, nMels: config.melFeatures)

        logger.info("Parakeet Unified offline models loaded (15 s window, 2 s overlap).")
    }

    // MARK: - Batch API

    /// A transcript and the per-token timings behind it.
    public struct TranscriptionWithTimings: Sendable {
        public let text: String
        public let tokenTimings: [TokenTiming]
        // Awaaz: what the listen probe keeps of the window, from `listen` only. ADR 0013 D452
        public let listened: ListenWindow?

        public init(text: String, tokenTimings: [TokenTiming], listened: ListenWindow? = nil) {
            self.text = text
            self.tokenTimings = tokenTimings
            self.listened = listened
        }
    }

    /// Transcribe 16 kHz mono samples of arbitrary length using overlapping
    /// 15 s windows.
    public func transcribe(_ samples: [Float]) async throws -> String {
        guard let tokenizer = tokenizer else { throw ASRError.notInitialized }
        let merged = try await decodedTokens(samples, tokenizer: tokenizer).tokens
        // Awaaz: no vocabulary rescoring.
        return tokenizer.decode(ids: merged.map(\.token))
    }

    /// Transcribe as `transcribe(_:)` does, additionally reporting the encoder
    /// frame each token was emitted at, converted to seconds.
    ///
    /// The offline path already carries these frames — the greedy RNNT decoder
    /// records one per emission and the overlap merge preserves them — so this
    /// costs nothing beyond the conversion. It is the batch counterpart to
    /// `StreamingUnifiedAsrManager.consumeTokenTimings()`, and its output feeds
    /// `buildWordTimings(from:)` the same way, for callers that need to align
    /// the transcript back to the audio (seeking, playback highlighting,
    /// word→speaker attribution).
    ///
    /// As in the streaming manager, RNNT tokens are emitted *at* a frame and
    /// have no intrinsic duration, so every token gets a provisional one-frame
    /// end that is clamped back only when it would overrun its successor. The
    /// spans are therefore not contiguous: a real pause stays visible as a gap
    /// between one token's end and the next one's start. The last token keeps
    /// its provisional end, clamped to the end of the clip. These are emission
    /// times rather than forced-alignment boundaries: the decoder emits once it
    /// has heard enough context, so a token's start can sit slightly after the
    /// word's true onset.
    public func transcribeWithTimings(_ samples: [Float]) async throws -> TranscriptionWithTimings {
        try await transcribeWithTimings(samples, listening: false)
    }

    // ADR 0013 D452
    /// Hears as `transcribeWithTimings(_:)` does, keeping for the listen probe what the pass
    /// computed of each word. The text and timings are the same; no model runs again.
    public func listen(_ samples: [Float]) async throws -> TranscriptionWithTimings {
        try await transcribeWithTimings(samples, listening: true)
    }

    private func transcribeWithTimings(
        _ samples: [Float], listening: Bool
    ) async throws -> TranscriptionWithTimings {
        guard let tokenizer = tokenizer else { throw ASRError.notInitialized }
        let (merged, listened) = try await decodedTokens(
            samples, tokenizer: tokenizer, listening: listening)
        let timings = Self.tokenTimings(
            from: merged,
            secondsPerFrame: Double(config.frameSamples) / Double(config.sampleRate),
            vocabulary: tokenizer.vocabulary,
            clipDuration: Double(samples.count) / Double(config.sampleRate)
        )
        // Awaaz: no vocabulary rescoring.
        let text = tokenizer.decode(ids: merged.map(\.token))
        return TranscriptionWithTimings(text: text, tokenTimings: timings, listened: listened)
    }

    /// Emission frames → seconds. Pure, so the back-fill rule can be tested
    /// without loading a 600M parameter model.
    ///
    /// `clipDuration` bounds the last token's provisional end, which the batch
    /// path can do because it knows the sample count up front and the streaming
    /// one cannot. Pass `nil` to leave it unbounded.
    static func tokenTimings(
        from emissions: [ChunkProcessor.TokenWindow],
        secondsPerFrame: Double,
        vocabulary: [Int: String],
        clipDuration: Double? = nil
    ) -> [TokenTiming] {
        var timings: [TokenTiming] = []
        timings.reserveCapacity(emissions.count)
        for emission in emissions {
            guard let piece = vocabulary[emission.token] else { continue }
            let start = Double(emission.timestamp) * secondsPerFrame
            // RNNT tokens have no intrinsic duration — back-fill the previous
            // token's end to this token's start so durations reflect real gaps.
            if let last = timings.indices.last, timings[last].endTime > start {
                let previous = timings[last]
                timings[last] = TokenTiming(
                    token: previous.token, tokenId: previous.tokenId,
                    startTime: previous.startTime, endTime: max(previous.startTime, start),
                    confidence: previous.confidence
                )
            }
            // Frontier token: provisional one-frame end, as in the streaming manager.
            timings.append(
                TokenTiming(
                    token: piece.replacingOccurrences(of: "\u{2581}", with: " "),
                    tokenId: emission.token,
                    startTime: start,
                    endTime: start + secondsPerFrame,
                    confidence: emission.confidence
                )
            )
        }
        // The frontier token's one-frame end is a guess; offline knows where the
        // audio actually stops, so don't hand callers a seek target past EOF.
        if let clipDuration, let last = timings.indices.last, timings[last].endTime > clipDuration {
            let previous = timings[last]
            timings[last] = TokenTiming(
                token: previous.token, tokenId: previous.tokenId,
                startTime: previous.startTime, endTime: max(previous.startTime, clipDuration),
                confidence: previous.confidence
            )
        }
        return timings
    }

    /// The merged, seam-collapsed token stream for the whole recording, in
    /// emission order. Shared by both batch entry points so the text they
    /// return cannot drift apart.
    private func decodedTokens(
        _ samples: [Float], tokenizer: Tokenizer, listening: Bool = false
    ) async throws -> (tokens: [ChunkProcessor.TokenWindow], listened: ListenWindow?) {
        var merged: [ChunkProcessor.TokenWindow] = []
        var listened: ListenWindow?
        // Awaaz: one window. Awaaz never hands the pass more than `RollingPass.windowSamples`,
        // one encoder run, so the overlap merge of FluidAudio's TDT pipeline is not copied.
        let merger = ChunkProcessor()
        let chunkStarts = layout.chunkStarts(totalSamples: samples.count)
        guard chunkStarts.count <= 1 else {
            throw ASRError.processingFailed("Unified whole-take pass heard more than one window")
        }
        for chunkStart in chunkStarts {
            let chunkEnd = min(chunkStart + layout.chunkSamples, samples.count)
            (merged, listened) = try await transcribeWindow(
                samples: samples, chunkStart: chunkStart, chunkEnd: chunkEnd,
                listening: listening ? tokenizer.vocabulary : nil
            )
        }

        merged.sort { $0.timestamp < $1.timestamp }
        return (
            merger.collapseSeamWordDuplicates(merged, vocabulary: tokenizer.vocabulary), listened
        )
    }

    private func transcribeWindow(
        samples: [Float], chunkStart: Int, chunkEnd: Int, listening vocabulary: [Int: String]?
    ) async throws -> (tokens: [ChunkProcessor.TokenWindow], listened: ListenWindow?) {
        guard let swiftMel = swiftMel, let encoder = encoder, let rnntDecoder = rnntDecoder
        else {
            throw ASRError.notInitialized
        }

        let validCount = chunkEnd - chunkStart

        // Window → mel (native Swift `AudioMelSpectrogram` + per_feature norm).
        var buffer = [Float](repeating: 0, count: layout.windowSamples)
        samples.withUnsafeBufferPointer { src in
            buffer.withUnsafeMutableBufferPointer { dst in
                dst.baseAddress!.update(from: src.baseAddress! + chunkStart, count: validCount)
            }
        }
        let (mel, melLength) = try swiftMel.features(window: buffer, validCount: validCount)

        let encoderOutput = try await encoder.prediction(
            from: UnifiedEncoderFeatureProvider(mel: mel, melLength: melLength)
        )
        guard let encoded = encoderOutput.featureValue(for: "encoder")?.multiArrayValue,
            let encodedLength = encoderOutput.featureValue(for: "encoder_length")?.multiArrayValue
        else {
            throw ASRError.processingFailed("Unified encoder failed to produce output")
        }

        // Each window decodes independently from a fresh RNNT state; the
        // overlap merge reconciles the seams (same design as the TDT path).
        try rnntDecoder.reset()
        let encoderLength = min(encodedLength[0].intValue, encoded.shape[2].intValue)
        // Awaaz: the top-k is read only for the listen probe. ADR 0013 D452
        rnntDecoder.readsTopK = vocabulary != nil
        defer { rnntDecoder.readsTopK = false }
        let emissions = try rnntDecoder.decode(
            encoded: encoded,
            frameRange: 0..<encoderLength,
            globalFrameOffset: chunkStart / config.frameSamples
        )
        let tokens = emissions.map {
            (token: $0.token, timestamp: $0.frame, confidence: $0.prob, duration: 0)
        }
        guard let vocabulary else { return (tokens, nil) }
        return (
            tokens,
            listened(
                to: emissions, in: encoded, frames: encoderLength, vocabulary: vocabulary,
                samples: samples[chunkStart..<chunkEnd],
                frameOffset: chunkStart / config.frameSamples)
        )
    }

    // ADR 0013 D452
    /// The listen probe's words of one window, read from the encoder output it already has.
    private func listened(
        to emissions: [UnifiedRnntDecoder.Emission], in encoded: MLMultiArray, frames: Int,
        vocabulary: [Int: String], samples: ArraySlice<Float>, frameOffset: Int
    ) -> ListenWindow? {
        guard encoded.dataType == .float32, encoded.shape.count == 3, frames > 0 else {
            logger.error("listen probe: the encoder output is not [1, D, T] float32")
            return nil
        }
        let dimension = encoded.shape[1].intValue
        let channelStride = encoded.strides[1].intValue
        let frameStride = encoded.strides[2].intValue
        let values = encoded.dataPointer.bindMemory(to: Float.self, capacity: encoded.count)
        let tokens = emissions.compactMap { emission -> ListenWindow.Token? in
            guard let piece = vocabulary[emission.token] else { return nil }
            return ListenWindow.Token(
                piece: piece.replacingOccurrences(of: "\u{2581}", with: " "),
                frame: emission.frame - frameOffset, confidence: emission.prob,
                entropy: emission.entropy)
        }
        return ListenWindow.listening(
            to: tokens, frames: frames, dimension: dimension,
            frameSeconds: Double(config.frameSamples) / Double(config.sampleRate),
            samples: samples, samplesPerFrame: config.frameSamples
        ) { channel, frame in
            values[channel * channelStride + frame * frameStride]
        }
    }
}
