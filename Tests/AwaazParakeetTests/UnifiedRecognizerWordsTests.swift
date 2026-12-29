import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazSpeech
import AwaazTestSupport
@preconcurrency import CoreML
import Foundation
import Testing

@testable import AwaazParakeet

final class ScriptedDecoder: WindowDecoding {
    let script: [UnifiedRnntDecoder.Emission]

    init(_ script: [UnifiedRnntDecoder.Emission]) {
        self.script = script
    }

    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        script.filter { frameRange.contains($0.frame - globalFrameOffset) }
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        let empty = try! MLMultiArray(shape: [1], dataType: .float32)
        return UnifiedRnntDecoder.Snapshot(token: 0, h: empty, c: empty)
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) {}

    func reset() throws {}
}

private final class BreakingEncoder: WindowEncoding {
    struct Broken: Error {}

    let runs: Runs
    let window: Int
    private let recording: RecordingEncoder

    init(runs: Runs, window: Int) {
        self.runs = runs
        self.window = window
        recording = RecordingEncoder(runs: runs)
    }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        let heard = try await recording.prediction(from: input)
        if await runs.labels.count == window { throw Broken() }
        return heard
    }
}

// ADR 0002 D192
@Suite struct UnifiedRecognizerWordsTests {
    static let vocab = #"""
        {"0": "\u2581plim", "1": ",", "2": "\u2581the", "3": "\u2581vor", "4": "rel",
         "5": "\u2581grask", "6": "\u2581plum", "7": "l"}
        """#

    static var script: [UnifiedRnntDecoder.Emission] {
        [
            .init(token: 0, frame: 3, prob: 0.95, alternatives: [(token: 6, prob: 0.03)]),
            .init(token: 1, frame: 5, prob: 0.4),
            .init(token: 2, frame: 12, prob: 0.99),
            .init(token: 3, frame: 20, prob: 0.9),
            .init(token: 4, frame: 22, prob: 0.5, alternatives: [(token: 7, prob: 0.2)]),
            .init(token: 5, frame: 40, prob: 0.8),
        ]
    }

    private func pcm(_ samples: [Float]) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(
            standardFormatWithSampleRate: SpeechAudio.sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let channel = buffer.floatChannelData![0]
        for (frame, sample) in samples.enumerated() { channel[frame] = sample }
        return buffer
    }

    private func captured(_ samples: [Float]) -> CapturedBuffer {
        let buffer = pcm(samples)
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: SpeechAudio.sampleRate),
            level: AudioLevel(measuring: buffer))
    }

    private func spoken(seconds: Double) -> CapturedBuffer {
        captured(
            (0..<Int(seconds * SpeechAudio.sampleRate)).map { frame in
                0.3 * Float(sin(2 * Double.pi * 200 * Double(frame) / SpeechAudio.sampleRate))
            })
    }

    private func noise(_ sizes: [Double], seed: UInt64) -> [[Float]] {
        var state = seed
        return sizes.map { seconds in
            (0..<Int(seconds * SpeechAudio.sampleRate)).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Float(state >> 40) / Float(1 << 24) * 0.6 - 0.3
            }
        }
    }

    private func windows(hearingOnly buffers: [[Float]], in folder: URL) async throws -> [[Float]] {
        let runs = Runs(holdsFirst: false)
        let engine = try LiveUnifiedEngine(
            config: UnifiedLatency.standard.config, encoder: RecordingEncoder(runs: runs),
            decoder: ScriptedDecoder(Self.script), vocab: folder.appending(path: "vocab.json"))
        let silence = UnifiedRecognizer.trailingSilence(for: UnifiedLatency.standard)
        let tail = [Float](repeating: 0, count: Int(silence * SpeechAudio.sampleRate))
        for buffer in buffers + [tail] where !buffer.isEmpty {
            try await engine.appendAudio(pcm(buffer))
            try await engine.processBufferedAudio()
        }
        _ = try await engine.finish()
        return await runs.windows[""] ?? []
    }

    private func recognizer(
        in folder: URL, runs: Runs, failingAt window: Int = 0
    ) async throws -> UnifiedRecognizer {
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        let vocab = folder.appending(path: "vocab.json")
        try Data(Self.vocab.utf8).write(to: vocab)
        let recognizer = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(
                    config: latency.config, encoder: BreakingEncoder(runs: runs, window: window),
                    decoder: ScriptedDecoder(Self.script), vocab: vocab)
            },
            loadWhole: { @concurrent _ in FakeWhole() })
        await recognizer.warmUp()
        await recognizer.setWholeTake(false)
        return recognizer
    }

    private struct Hearing: Equatable {
        var text = ""
        var updates: [String] = []
        var windows: [[Float]] = []
    }

    private func hear(
        _ buffers: [[Float]], catchingUp: Bool, in folder: URL
    ) async throws -> Hearing {
        let runs = Runs(holdsFirst: false)
        let recognizer = try await recognizer(in: folder, runs: runs)
        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        for buffer in buffers {
            await recognizer.feed(captured(buffer))
            if catchingUp {
                try #require(await eventually { await !recognizer.isHearingLive })
            }
        }
        var hearing = Hearing(text: try await recognizer.finish())
        for try await update in updates { hearing.updates.append(update.text) }
        hearing.windows = await runs.windows[""] ?? []
        return hearing
    }

    // ADR 0002 D179
    @Test(arguments: [
        [], [0.02], [0.5], [4], [0.02, 0, 1.3, 0, 0.7, 2], Array(repeating: 0.02, count: 200),
    ])
    func audioFedAtOnceIsHeardAsAudioFedOneBufferAtATime(sizes: [Double]) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-words-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let buffers = noise(sizes, seed: 7)
        let atOnce = try await hear(buffers, catchingUp: false, in: folder)
        let caughtUp = try await hear(buffers, catchingUp: true, in: folder)
        #expect(atOnce.text == caughtUp.text)
        #expect(atOnce.updates == caughtUp.updates)
        let sameWindows = atOnce.windows == caughtUp.windows
        #expect(sameWindows, "audio fed at once was heard as other audio")
        guard sizes.reduce(0, +) > 3.5 else { return }
        #expect(atOnce.text == "plim, the vorrel grask")
        let heardAsFed = try await windows(hearingOnly: buffers, in: folder) == atOnce.windows
        #expect(heardAsFed, "a buffer was moved, repeated or left out")
    }

    // ADR 0002 D179
    @Test func aTakeAfterACancelWithAFullQueueHearsOnlyItsOwnAudio() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-words-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let runs = Runs(holdsFirst: true)
        let recognizer = try await recognizer(in: folder, runs: runs)
        let sizes = [Double](repeating: 0.02, count: 300)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for buffer in noise(sizes, seed: 1) { await recognizer.feed(captured(buffer)) }
        for await _ in runs.firstEntered { break }
        let cancelling = Task { await recognizer.cancel() }
        try #require(await eventually { await recognizer.cancelCalls == 1 })
        await runs.release()
        await cancelling.value
        #expect(await runs.labels.count == 1)

        let own = noise(sizes, seed: 2)
        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for buffer in own { await recognizer.feed(captured(buffer)) }
        _ = try await recognizer.finish()
        let heard = await runs.windows[""]?.dropFirst().map { $0 }
        let heardItsOwn = try await windows(hearingOnly: own, in: folder) == heard
        #expect(heardItsOwn, "the take heard other audio than its own")
    }

    // ADR 0002 D179
    @Test func aModelErrorWithAudioQueuedFailsOnlyItsTake() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-words-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let runs = Runs(holdsFirst: false)
        let recognizer = try await recognizer(in: folder, runs: runs, failingAt: 3)
        let sizes = [Double](repeating: 0.02, count: 300)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for buffer in noise(sizes, seed: 1) { await recognizer.feed(captured(buffer)) }
        await #expect(throws: RecognitionError.self) { try await recognizer.finish() }
        #expect(await runs.labels.count == 3)

        await recognizer.warmUp()
        let own = noise(sizes, seed: 2)
        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for buffer in own { await recognizer.feed(captured(buffer)) }
        _ = try await recognizer.finish()
        let heard = await runs.windows[""]?.dropFirst(3).map { $0 }
        let heardItsOwn = try await windows(hearingOnly: own, in: folder) == heard
        #expect(heardItsOwn, "the take heard other audio than its own")
    }

    @Test func aStreamedTakesWordsJoinIntoItsText() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-words-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let recognizer = try await recognizer(in: folder, runs: Runs(holdsFirst: false))

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for _ in 0..<8 {
            await recognizer.feed(spoken(seconds: 0.5))
        }
        let text = try await recognizer.finish()

        #expect(text == "plim, the vorrel grask")
        let words = try #require(await recognizer.lastFinishWords)
        #expect(words.map(\.text) == ["plim,", "the", "vorrel", "grask"])
        #expect(words.map(\.text).joined(separator: " ") == text)
        #expect(HeardWord.aligned(words, to: text) == words)
        #expect(words.map(\.confidence) == [0.95, 0.99, 0.5, 0.8])
        #expect(words[0].alternatives.map(\.text) == ["plum"])
        #expect(words[2].alternatives.map(\.text) == ["vorl"])
        #expect(zip(words, words.dropFirst()).allSatisfy { $0.start < $1.start })
    }
}
