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
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int,
        from state: UnifiedRnntDecoder.State?
    ) throws -> (emissions: [UnifiedRnntDecoder.Emission], state: UnifiedRnntDecoder.State) {
        let count = (state?.token ?? 0) + 1
        let empty = try MLMultiArray(shape: [1], dataType: .float32)
        return (
            [UnifiedRnntDecoder.Emission(token: 0, frame: Int(count), prob: 1)],
            UnifiedRnntDecoder.State(token: count, h: empty, c: empty)
        )
    }
}

@Suite struct LiveUnifiedEngineTests {
    private func tone(seconds: Double, hertz: Double = 200, from first: Int = 0) -> [Float] {
        (0..<Int(seconds * 16_000)).map { frame in
            0.3 * Float(sin(2 * Double.pi * hertz * Double(first + frame) / 16_000))
        }
    }

    private func piece(_ index: Int, hertz: Double) -> [Float] {
        tone(seconds: 0.32, hertz: hertz, from: index * 5_120)
    }

    private func recording(_ runs: Runs, vocab: URL) throws -> LiveUnifiedEngine {
        try LiveUnifiedEngine(
            config: UnifiedConfig(), encoder: RecordingEncoder(runs: runs),
            decoder: CountingDecoder(), vocab: vocab)
    }

    private func process(_ engine: LiveUnifiedEngine, as label: String) async throws {
        try await RunLabel.$current.withValue(label) {
            try await engine.processBufferedAudio()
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
        await engine.appendAudio(tone(seconds: 0.5))
        let abandoned = Task { try await engine.finish() }
        for await _ in gate.firstEntered { break }

        await engine.reset()
        // ADR 0002 D120
        await engine.appendAudio(tone(seconds: 3))
        await gate.release()

        await #expect(throws: CancellationError.self) { try await abandoned.value }
        #expect(await gate.windows == 1)
        try await engine.processBufferedAudio()
        #expect(await gate.windows == 2)
    }

    // ADR 0002 D189
    @Test func theDecoderGoesOnFromTheLastWindowAndAPeekChangesNothing() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: false)
        let engine = try recording(runs, vocab: vocab)
        for _ in 0..<2 {
            for index in 0..<13 {
                await engine.appendAudio(piece(index, hertz: 200))
                try await engine.processBufferedAudio()
                _ = try await engine.peek()
            }
            _ = try await engine.finish()
            let heard = await engine.consumeTokenTimings().map(\.start)
            #expect(heard == (1...4).map { Double($0) * UnifiedConfig.secondsPerFrame })
            await engine.reset()
        }
    }

    // ADR 0002 D190
    @Test func aTakeWaitsForTheRunAnAbandonedTakeLeftInTheEncoder() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        await engine.appendAudio(tone(seconds: 6))
        let abandoned = Task { try await process(engine, as: "abandoned") }
        for await _ in runs.firstEntered { break }
        await engine.reset()
        await engine.appendAudio(tone(seconds: 6))
        let take = Task { try await process(engine, as: "take") }
        try #require(await eventually { await engine.waitingRuns == 1 })
        #expect(await runs.labels == ["abandoned"])

        await runs.release()
        try await abandoned.value
        try await take.value

        #expect(await runs.labels == ["abandoned"] + Array(repeating: "take", count: 4))
    }

    // ADR 0002 D190
    @Test func aWindowQueuedAcrossAResetNeverReachesTheEncoder() async throws {
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let runs = Runs(holdsFirst: true)
        let engine = try recording(runs, vocab: vocab)
        await engine.appendAudio(tone(seconds: 3))
        let first = Task { try await process(engine, as: "first") }
        for await _ in runs.firstEntered { break }
        await engine.reset()
        await engine.appendAudio(tone(seconds: 3))
        let queued = Task { try await process(engine, as: "queued") }
        try #require(await eventually { await engine.waitingRuns == 1 })

        await engine.reset()
        await runs.release()
        try await queued.value
        try await first.value

        #expect(await runs.labels == ["first"])
    }
}
