@preconcurrency import CoreML
import Foundation
import os

/// Sorts one call's voices from its audio as it arrives, keeping no audio past the windows that need it.
public final class SpeakerPass: VoiceSorting {
    private let directory: URL
    private let config = OfflineDiarizerConfig.default
    private var feed: WindowFeed
    private var findings = Findings()
    private var live = LiveVoices()
    private var models: OfflineDiarizerModels?
    private var warmed = false
    private var busy = false
    private var finishing = false
    private var done = false

    /// A pass for one call, with the speaker models in the folder `models`.
    public init(models: URL) {
        directory = models
        feed = WindowFeed(window: config.samplesPerWindow, step: config.samplesPerStep)
    }

    /// The largest retained rolling audio tail, in seconds.
    public var mostHeldSeconds: TimeInterval {
        Double(feed.mostHeld) / Double(WindowFeed.sampleRate)
    }

    var holdsModels: Bool { models != nil }

    // ADR 0016 D22
    /// The voices heard so far, before the call ends; nil once it has finished.
    public func voicesSoFar() async -> LiveVoices? {
        done ? nil : live
    }

    var skippedWindows: Int { feed.skipped }
    var windows: Int { findings.windows }

    /// Adds 16 kHz mono samples that start `start` seconds into the call; a gap before them is silence, and a part before the call's start or before what already came is dropped.
    public func add(_ samples: [Float], at start: TimeInterval) async throws {
        try Task.checkCancellation()
        begin()
        defer { busy = false }
        precondition(!finishing, "a pass takes no audio once it finishes")
        let first = WindowFeed.sample(at: start)
        for slice in feed.slices(of: samples, at: first) {
            try await run(final: false, silentUntil: first, silenceGoesOn: samples.isEmpty)
            feed.append(slice)
        }
        try await run(final: false, silentUntil: first, silenceGoesOn: samples.isEmpty)
        try Task.checkCancellation()
    }

    /// Runs the last windows and sorts the call's voices, then lets go of the models.
    public func finish() async throws -> SpeakerSorting {
        try Task.checkCancellation()
        begin()
        defer { busy = false }
        finishing = true
        try await run(final: true)
        let end = Double(feed.received) / Double(WindowFeed.sampleRate)
        let sorting: SpeakerSorting
        if let models, !findings.embeddings.isEmpty {
            sorting = try await Self.cluster(findings, models: models, config: config, until: end)
        } else {
            sorting = SpeakerSorting(spans: [], speech: [], centroids: [])
        }
        try Task.checkCancellation()
        Log.speakers.notice(
            "sorted \(sorting.speakers, privacy: .public) voices in \(end, format: .fixed(precision: 1), privacy: .public) s from \(self.findings.windows, privacy: .public) windows, \(self.feed.skipped, privacy: .public) skipped"
        )
        // ADR 0016 D9
        models = nil
        findings = Findings()
        live = LiveVoices()
        done = true
        return sorting
    }

    // ADR 0016 D8
    private func begin() {
        precondition(!busy, "a pass takes one call at a time")
        precondition(!done, "a pass sorts one call")
        busy = true
    }

    // ADR 0016 D8
    private func run(
        final: Bool, silentUntil end: Int = 0, silenceGoesOn: Bool = false
    ) async throws {
        let ready = feed.ready(final: final, silentUntil: end, silenceGoesOn: silenceGoesOn)
        if !ready.run.isEmpty {
            try Task.checkCancellation()
            let models = try await loaded()
            let analysis = try await Self.analyze(
                feed.audio, windows: ready.run, models: models, config: config, warmup: !warmed)
            try Task.checkCancellation()
            warmed = true
            findings.keep(analysis)
            // ADR 0016 D22
            live.take(analysis)
        }
        feed.advance(past: ready)
    }

    // ADR 0016 D9
    private func loaded() async throws -> OfflineDiarizerModels {
        if let models { return models }
        let loaded = try await SpeakerModels.load(from: directory)
        models = loaded
        return loaded
    }

    // ADR 0016 D8
    @concurrent
    static func analyze(
        _ audio: FeedAudio, windows: [Int], models: OfflineDiarizerModels,
        config: OfflineDiarizerConfig, warmup: Bool
    ) async throws -> WindowAnalysis {
        try Task.checkCancellation()
        let segmentation = try await OfflineSegmentationProcessor().process(
            audioSource: audio, segmentationModel: models.segmentationModel, config: config,
            windowOffsets: windows, warmup: warmup)
        try Task.checkCancellation()
        let extractor = OfflineEmbeddingExtractor(
            fbankModel: models.fbankModel, embeddingModel: models.embeddingModel,
            pldaTransform: PLDATransform(pldaRhoModel: models.pldaRhoModel, psi: models.pldaPsi),
            config: config)
        let embeddings = try await extractor.extractEmbeddings(
            audioSource: audio, segmentation: segmentation, warmup: warmup)
        return WindowAnalysis(segmentation, embeddings)
    }

    // ADR 0016 D7
    @concurrent
    private static func cluster(
        _ findings: Findings, models: OfflineDiarizerModels, config: OfflineDiarizerConfig,
        until end: TimeInterval
    ) async throws -> SpeakerSorting {
        try Task.checkCancellation()
        let prepared = findings.prepared
        try Task.checkCancellation()
        let manager = OfflineDiarizerManager(config: config)
        manager.initialize(models: models)
        let result = try manager.cluster(prepared)
        try Task.checkCancellation()
        return SpeakerSorting(result, until: end)
    }
}
