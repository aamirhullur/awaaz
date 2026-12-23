import AVFAudio
import AwaazAudio
import AwaazSpeech
@preconcurrency import CoreML
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazParakeet

actor EncoderGate {
    private(set) var calls = 0
    private var held: CheckedContinuation<Void, Never>?
    private var released = false
    private let entered: AsyncStream<Void>.Continuation
    let firstEntered: AsyncStream<Void>

    init() {
        (firstEntered, entered) = AsyncStream<Void>.makeStream()
    }

    func enter() async {
        calls += 1
        guard calls == 1, !released else { return }
        entered.yield()
        await withCheckedContinuation { held = $0 }
    }

    func release() {
        released = true
        held?.resume()
        held = nil
    }
}

nonisolated final class GatedEncoder: WindowEncoding {
    let gate: EncoderGate

    init(gate: EncoderGate) {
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

nonisolated private struct LoudnessWhole: WholeTakeHearing {
    // ADR 0002 D194
    var gate: EncoderGate?

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        await gate?.enter()
        let word = (samples.max() ?? 0) > 0.25 ? " alpha" : " bravo"
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: word,
            tokenTimings: [
                TokenTiming(token: word, tokenId: 0, startTime: 0.1, endTime: 0.3, confidence: 1)
            ])
    }
}

// ADR 0002 D135
@Suite struct RoutedRecognizerTests {
    private func audio(amplitude: Float) -> CapturedBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_000)!
        buffer.frameLength = 8_000
        let channel = buffer.floatChannelData![0]
        for frame in 0..<8_000 {
            channel[frame] = amplitude * Float(sin(2 * Double.pi * 200 * Double(frame) / 16_000))
        }
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: 16_000),
            level: AudioLevel(measuring: buffer))
    }

    private let english = Locale(identifier: "en_US")

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-routed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        return folder
    }

    private func unified(
        encoder gate: EncoderGate, whole: LoudnessWhole, in folder: URL
    ) async throws -> UnifiedRecognizer {
        let vocab = folder.appending(path: "vocab.json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        let unified = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(
                    config: latency.config, encoder: GatedEncoder(gate: gate), vocab: vocab)
            },
            loadWhole: { @concurrent _ in whole })
        await unified.warmUp()
        return unified
    }

    // ADR 0002 D194
    @Test func aCancelAfterTheAnswerWaitsForTheEngine() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = EncoderGate()
        let unified = try await unified(encoder: gate, whole: LoudnessWhole(), in: folder)
        let router = RoutedRecognizer(apple: FakeRecognizer(live: "apple"), unified: unified)

        _ = try await router.start(locale: english, vocabulary: [])
        for _ in 0..<12 { await router.feed(audio(amplitude: 0.3)) }
        for await _ in gate.firstEntered { break }
        #expect(try await router.finish().hasPrefix("alpha"))
        await #expect(throws: RecognitionError.self, "the engine still hears the take") {
            _ = try await router.hear(piece: [0.1])
        }
        let cancelling = Task { await router.cancel() }
        await gate.release()
        await cancelling.value
        _ = try await router.hear(piece: [0.1])
        await router.untilPutAway()
    }

    // ADR 0002 D136
    @Test func aCancelDuringTheFinishReachesUnified() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = EncoderGate()
        let whole = EncoderGate()
        let unified = try await unified(
            encoder: gate, whole: LoudnessWhole(gate: whole), in: folder)
        let router = RoutedRecognizer(apple: FakeRecognizer(live: "apple"), unified: unified)

        _ = try await router.start(locale: english, vocabulary: [])
        await router.feed(audio(amplitude: 0.3))
        let abandoned = Task { try await router.finish() }
        for await _ in gate.firstEntered { break }
        await router.cancel()

        _ = try await router.start(locale: english, vocabulary: [])
        await router.feed(audio(amplitude: 0.2))
        await gate.release()
        await whole.release()
        await #expect(throws: (any Error).self) { try await abandoned.value }
        let text = try await router.finish()
        #expect(text == "bravo")
    }
}
