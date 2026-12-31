import Foundation
import os

/// Sorts one call's voices from its audio as it arrives, keeping no audio past the windows that need it.
public final class SpeakerPass: VoiceSorting {
    private let directory: URL
    private let config = OfflineDiarizerConfig.default
    private var feed: WindowFeed
    private var findings: [WindowAnalysis] = []
    private var live: LiveVoices? = LiveVoices()
    private var models: OfflineDiarizerModels?
    private var busy = false
    private var finishing = false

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
        live
    }

    var skippedWindows: Int { feed.skipped }
    var windows: Int { findings.count }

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
        if let models, findings.contains(where: { !$0.voices.isEmpty }) {
            sorting = try await Self.cluster(findings, models: models, config: config, until: end)
        } else {
            sorting = SpeakerSorting(spans: [], speech: [], centroids: [])
        }
        try Task.checkCancellation()
        Log.speakers.notice(
            "sorted \(sorting.speakers, privacy: .public) voices in \(end, format: .fixed(precision: 1), privacy: .public) s from \(self.windows, privacy: .public) windows, \(self.feed.skipped, privacy: .public) skipped"
        )
        // ADR 0016 D9
        models = nil
        findings = []
        live = nil
        return sorting
    }

    // ADR 0016 D8
    private func begin() {
        precondition(!busy, "a pass takes one call at a time")
        precondition(live != nil, "a pass sorts one call")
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
            let analyzed = try await Self.analyze(feed.audio, windows: ready.run, models: models)
            try Task.checkCancellation()
            findings += analyzed
            // ADR 0016 D22
            for window in analyzed { live?.take(window) }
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
        _ audio: FeedAudio, windows: [Int], models: OfflineDiarizerModels
    ) async throws -> [WindowAnalysis] {
        try Task.checkCancellation()
        let length = OfflineDiarizerConfig.default.samplesPerWindow
        let samples = try windows.map { try audio.window(at: $0, count: length) }
        let masks = try OfflineSegmentationProcessor.masks(
            of: samples, by: models.segmentationModel)
        try Task.checkCancellation()
        let voices = try OfflineEmbeddingExtractor.voices(
            in: samples, masks: masks, models: models)
        let rate = Double(WindowFeed.sampleRate)
        return windows.indices.map { index in
            WindowAnalysis(
                offset: Double(windows[index]) / rate,
                frameDuration: Double(length) / rate / Double(masks[index].count),
                mask: masks[index], voices: voices[index])
        }
    }

    // ADR 0016 D7
    @concurrent
    private static func cluster(
        _ findings: [WindowAnalysis], models: OfflineDiarizerModels, config: OfflineDiarizerConfig,
        until end: TimeInterval
    ) async throws -> SpeakerSorting {
        try Task.checkCancellation()
        let result = try OfflineDiarizerManager.cluster(
            findings, psi: models.pldaPsi, config: config)
        try Task.checkCancellation()
        return SpeakerSorting(result, until: end)
    }
}
