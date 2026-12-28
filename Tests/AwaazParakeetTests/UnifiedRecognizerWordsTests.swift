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

    private func spoken(seconds: Double) -> CapturedBuffer {
        let frames = AVAudioFrameCount(seconds * SpeechAudio.sampleRate)
        let format = AVAudioFormat(
            standardFormatWithSampleRate: SpeechAudio.sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(frames, 1))!
        buffer.frameLength = frames
        let channel = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            channel[frame] =
                0.3 * Float(sin(2 * Double.pi * 200 * Double(frame) / SpeechAudio.sampleRate))
        }
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: SpeechAudio.sampleRate),
            level: AudioLevel(measuring: buffer))
    }

    private func recognizer(in folder: URL, runs: Runs) async throws -> UnifiedRecognizer {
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
                    config: latency.config, encoder: RecordingEncoder(runs: runs),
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
        var windows: [String: [[Float]]] = [:]
    }

    private func hear(_ sizes: [Double], catchingUp: Bool) async throws -> Hearing {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-words-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let runs = Runs(holdsFirst: false)
        let recognizer = try await recognizer(in: folder, runs: runs)
        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        for size in sizes {
            await recognizer.feed(spoken(seconds: size))
            if catchingUp {
                try #require(await eventually { await !recognizer.isHearingLive })
            }
        }
        var hearing = Hearing(text: try await recognizer.finish())
        for try await update in updates { hearing.updates.append(update.text) }
        hearing.windows = await runs.windows
        return hearing
    }

    // ADR 0002 D179
    @Test(arguments: [
        [], [0.02], [0.5], [4], [0.02, 0, 1.3, 0, 0.7, 2], Array(repeating: 0.02, count: 200),
    ])
    func audioFedAtOnceIsHeardAsAudioFedOneBufferAtATime(sizes: [Double]) async throws {
        let atOnce = try await hear(sizes, catchingUp: false)
        #expect(try await hear(sizes, catchingUp: true) == atOnce)
        if sizes.reduce(0, +) > 3.5 { #expect(atOnce.text == "plim, the vorrel grask") }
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
