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

// ADR 0002 D194
final class FailingEncoder: WindowEncoding {
    struct Broken: Error {}

    let gate: Gate

    init(gate: Gate) {
        self.gate = gate
    }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        await gate.enter()
        throw Broken()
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
        let melLength = try #require(input.featureValue(for: "mel_length")?.multiArrayValue)
        await runs.enter(RunLabel.current, mel: (0..<mel.count).map { mel[$0].floatValue })
        let frames = melLength[0].intValue / 8
        let encoded = try MLMultiArray(shape: [1, 1, NSNumber(value: frames)], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: frames)
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

final class CountingDecoder: WindowDecoding {
    private var count: Int32 = 0

    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        count += 1
        return [UnifiedRnntDecoder.Emission(token: 0, frame: Int(count), prob: 1)]
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        let empty = try! MLMultiArray(shape: [1], dataType: .float32)
        return UnifiedRnntDecoder.Snapshot(token: count, h: empty, c: empty)
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) {
        count = snapshot.token
    }

    func reset() throws {
        count = 0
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
            config: UnifiedConfig(), encoder: RecordingEncoder(runs: runs),
            decoder: CountingDecoder(), vocab: vocab)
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

    // ADR 0002 D189
    @Test func eachStreamDecodesFromItsOwnStateWhenStreamsAreFedInTurn() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let alone = try recording(Runs(holdsFirst: false), vocab: vocab)
        for index in 0..<13 {
            try await alone.appendAudio(piece(index, hertz: 200))
            try await alone.processBufferedAudio()
        }
        _ = try await alone.finish()
        let heard = await alone.consumeTokenTimings().map(\.startTime)

        let engine = try recording(Runs(holdsFirst: false), vocab: vocab)
        for index in 0..<13 {
            for track in 0..<2 {
                try await engine.appendAudio(
                    piece(index, hertz: 200), to: .preview(track: track))
                try await engine.processBufferedAudio(of: .preview(track: track))
            }
        }
        for track in 0..<2 { _ = try await engine.finish(of: .preview(track: track)) }

        #expect(heard.count == 4)
        #expect(await engine.consumeTokenTimings(of: .preview(track: 0)).map(\.startTime) == heard)
        #expect(await engine.consumeTokenTimings(of: .preview(track: 1)).map(\.startTime) == heard)
    }

    // ADR 0002 D190
    @Test func aTakesFlushKeepsTheEncoderPastAPreviewWaiting() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        try await engine.appendAudio(tone(seconds: 6), to: .preview(track: 0))
        try await engine.appendAudio(tone(seconds: 4))
        let call = Task { try await process(engine, .preview(track: 0), as: "call") }
        for await _ in runs.firstEntered { break }
        let take = Task { try await finish(engine, .take, as: "take") }
        try #require(await eventually { await engine.waitingRuns == 1 })

        await runs.release()
        try await take.value
        try await call.value

        let labels = await runs.labels
        let takes = labels.indices.filter { labels[$0] == "take" }
        #expect(takes.count == 3)
        #expect(takes == Array(1...takes.count))
    }

    // ADR 0002 D190
    @Test func aWindowQueuedAcrossAResetOfItsStreamNeverReachesTheEncoder() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        try await engine.appendAudio(tone(seconds: 3), to: .preview(track: 0))
        try await engine.appendAudio(tone(seconds: 3))
        let call = Task { try await process(engine, .preview(track: 0), as: "call") }
        for await _ in runs.firstEntered { break }
        let take = Task { try await process(engine, .take, as: "take") }
        try #require(await eventually { await engine.waitingRuns == 1 })

        try await engine.reset()
        await runs.release()
        try await take.value
        try await call.value

        #expect(await runs.labels == ["call"])
    }

    // ADR 0002 D190
    @Test func thePreviewThatRanLastWaitsBehindTheOtherTrack() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        for track in 0..<2 {
            try await engine.appendAudio(tone(seconds: 3), to: .preview(track: track))
        }
        let call = Task { try await process(engine, .preview(track: 0), as: "call") }
        for await _ in runs.firstEntered { break }
        let peek = Task {
            try await RunLabel.$current.withValue("peek") {
                _ = try await engine.peek(of: .preview(track: 0))
            }
        }
        try #require(await eventually { await engine.waitingRuns == 1 })
        let you = Task { try await process(engine, .preview(track: 1), as: "you") }
        try #require(await eventually { await engine.waitingRuns == 2 })

        await runs.release()
        try await call.value
        try await peek.value
        try await you.value

        #expect(await runs.labels == ["call", "you", "peek"])
    }
}
