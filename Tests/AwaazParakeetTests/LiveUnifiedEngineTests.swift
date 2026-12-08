import AVFAudio
import AwaazTestSupport
@preconcurrency import CoreML
import Foundation
import Testing

@testable import AwaazParakeet

actor Gate {
    private(set) var windows = 0
    private var held: CheckedContinuation<Void, Never>?
    private var released = false
    private let entered: AsyncStream<Void>.Continuation
    let firstEntered: AsyncStream<Void>

    init() {
        (firstEntered, entered) = AsyncStream<Void>.makeStream()
    }

    func enter() async {
        windows += 1
        guard windows == 1, !released else { return }
        entered.yield()
        await withCheckedContinuation { held = $0 }
    }

    func release() {
        released = true
        held?.resume()
        held = nil
    }
}

final class HeldEncoder: WindowEncoding {
    let gate: Gate

    init(gate: Gate) {
        self.gate = gate
    }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        await gate.enter()
        let encoded = try MLMultiArray(shape: [1, 1, 8], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = 8
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

enum RunLabel {
    @TaskLocal static var current = ""
}

actor Runs {
    private(set) var labels: [String] = []
    private(set) var windows: [String: [[Float]]] = [:]
    private var holdsFirst: Bool
    private var held: CheckedContinuation<Void, Never>?
    private let entered: AsyncStream<Void>.Continuation
    let firstEntered: AsyncStream<Void>

    init(holdsFirst: Bool) {
        self.holdsFirst = holdsFirst
        (firstEntered, entered) = AsyncStream<Void>.makeStream()
    }

    func enter(_ label: String, mel: [Float]) async {
        labels.append(label)
        windows[label, default: []].append(mel)
        guard holdsFirst, labels.count == 1 else { return }
        entered.yield()
        await withCheckedContinuation { held = $0 }
    }

    func release() {
        holdsFirst = false
        held?.resume()
        held = nil
    }
}

final class RecordingEncoder: WindowEncoding {
    let runs: Runs

    init(runs: Runs) {
        self.runs = runs
    }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        let mel = try #require(input.featureValue(for: "mel")?.multiArrayValue)
        await runs.enter(RunLabel.current, mel: (0..<mel.count).map { mel[$0].floatValue })
        let encoded = try MLMultiArray(shape: [1, 1, 8], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = 8
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

@Suite struct LiveUnifiedEngineTests {
    private func tone(seconds: Double, hertz: Double = 200, from first: Int = 0) -> AVAudioPCMBuffer
    {
        let frames = AVAudioFrameCount(seconds * 16_000)
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let channel = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            channel[frame] =
                0.3 * Float(sin(2 * Double.pi * hertz * Double(first + frame) / 16_000))
        }
        return buffer
    }

    private func piece(_ index: Int, hertz: Double) -> AVAudioPCMBuffer {
        tone(seconds: 0.32, hertz: hertz, from: index * 5_120)
    }

    private func recording(_ runs: Runs, vocab: URL) throws -> LiveUnifiedEngine {
        try LiveUnifiedEngine(
            config: UnifiedConfig(), encoder: RecordingEncoder(runs: runs), vocab: vocab)
    }

    private func process(
        _ engine: LiveUnifiedEngine, _ stream: LiveStream, as label: String
    )
        async throws
    {
        try await RunLabel.$current.withValue(label) {
            try await engine.processBufferedAudio(of: stream)
        }
    }

    private func finish(
        _ engine: LiveUnifiedEngine, _ stream: LiveStream, as label: String
    )
        async throws
    {
        _ = try await RunLabel.$current.withValue(label) {
            try await engine.finish(of: stream)
        }
    }

    private func vocab() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-vocab-\(UUID().uuidString).json")
        try Data(#"{"0": "a"}"#.utf8).write(to: url)
        return url
    }

    // ADR 0002 D119
    @Test func aResetUnderAFinishLeavesTheNextTakeAlone() async throws {
        let gate = Gate()
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let engine = try LiveUnifiedEngine(
            config: UnifiedConfig(), encoder: HeldEncoder(gate: gate), vocab: vocab)
        try await engine.appendAudio(tone(seconds: 0.5))
        let abandoned = Task { try await engine.finish() }
        for await _ in gate.firstEntered { break }

        try await engine.reset()
        // ADR 0002 D120
        try await engine.appendAudio(tone(seconds: 3))
        await gate.release()

        await #expect(throws: CancellationError.self) { try await abandoned.value }
        #expect(await gate.windows == 1)
        try await engine.processBufferedAudio()
        #expect(await gate.windows == 2)
    }

    // ADR 0002 D189
    @Test func streamsFedInTurnSendTheEncoderWhatEachSendsAlone() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        func alone(_ hertz: Double) async throws -> [[Float]] {
            let runs = Runs(holdsFirst: false)
            let engine = try recording(runs, vocab: vocab)
            for index in 0..<13 {
                try await engine.appendAudio(piece(index, hertz: hertz))
                try await process(engine, .take, as: "alone")
            }
            try await finish(engine, .take, as: "alone")
            return await runs.windows["alone"] ?? []
        }
        let call = try await alone(200)
        let you = try await alone(330)

        let runs = Runs(holdsFirst: false)
        let engine = try recording(runs, vocab: vocab)
        for index in 0..<13 {
            try await engine.appendAudio(piece(index, hertz: 200), to: .preview(track: 0))
            try await process(engine, .preview(track: 0), as: "call")
            try await engine.appendAudio(piece(index, hertz: 330), to: .preview(track: 1))
            try await process(engine, .preview(track: 1), as: "you")
        }
        try await finish(engine, .preview(track: 0), as: "call")
        try await finish(engine, .preview(track: 1), as: "you")

        #expect(call.count == 4)
        #expect(await runs.windows["call"] == call)
        #expect(await runs.windows["you"] == you)
    }

    // ADR 0002 D190
    @Test func aTakeWaitsForAtMostOnePreviewRunThenGoesFirst() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        for stream in [LiveStream.preview(track: 0), .preview(track: 1), .take] {
            try await engine.appendAudio(tone(seconds: 3), to: stream)
        }
        let call = Task { try await process(engine, .preview(track: 0), as: "call") }
        for await _ in runs.firstEntered { break }
        let you = Task { try await process(engine, .preview(track: 1), as: "you") }
        try #require(await eventually { await engine.waitingRuns == 1 })
        let take = Task { try await process(engine, .take, as: "take") }
        try #require(await eventually { await engine.waitingRuns == 2 })

        await runs.release()
        try await call.value
        try await you.value
        try await take.value

        #expect(await runs.labels == ["call", "take", "you"])
    }

    // ADR 0002 D190
    @Test func twoPreviewsTakeTurnsOnTheEncoder() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        for stream in [LiveStream.preview(track: 0), .preview(track: 1)] {
            try await engine.appendAudio(tone(seconds: 6), to: stream)
        }
        let call = Task { try await process(engine, .preview(track: 0), as: "call") }
        for await _ in runs.firstEntered { break }
        let you = Task { try await process(engine, .preview(track: 1), as: "you") }
        try #require(await eventually { await engine.waitingRuns == 1 })

        await runs.release()
        try await call.value
        try await you.value

        #expect(await runs.labels == Array(repeating: ["call", "you"], count: 4).flatMap { $0 })
    }
}
