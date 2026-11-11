import AVFAudio
import AwaazAudio
import AwaazSpeech
@preconcurrency import CoreML
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazParakeet

/// Holds the first encoder window until the test lets it go.
private actor EncoderGate {
    private var calls = 0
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

/// An encoder that answers every window with eight frames of zeros, the first once its gate
/// opens.
nonisolated private final class GatedEncoder: WindowEncoding {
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

/// A whole-take pass that hears a loud take as "alpha" and a quieter one as "bravo".
nonisolated private struct LoudnessWhole: WholeTakeHearing {
    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        let word = (samples.max() ?? 0) > 0.25 ? " alpha" : " bravo"
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: word,
            tokenTimings: [
                TokenTiming(token: word, tokenId: 0, startTime: 0.1, endTime: 0.3, confidence: 1)
            ])
    }
}

/// The router the app takes its live engine from, over the real Unified recognizer and engine.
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

    /// A take cancelled while its finish is in Unified's encoder is cancelled there, though the
    /// router already handed the finish on: the next English take then starts on Unified and
    /// hears only its own words. Before, the cancel reached no engine, and Unified refused the
    /// next take as already running.
    @Test func aCancelDuringTheFinishReachesUnified() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-routed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let vocab = folder.appending(path: "vocab.json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        let gate = EncoderGate()
        let unified = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(
                    config: latency.config, encoder: GatedEncoder(gate: gate), vocab: vocab)
            },
            loadWhole: { @concurrent _ in LoudnessWhole() })
        await unified.warmUp()
        let router = RoutedRecognizer(apple: FakeRecognizer(live: "apple"), unified: unified)
        let english = Locale(identifier: "en_US")

        _ = try await router.start(locale: english, vocabulary: [])
        await router.feed(audio(amplitude: 0.3))
        let abandoned = Task { try await router.finish() }
        for await _ in gate.firstEntered { break }
        await router.cancel()

        _ = try await router.start(locale: english, vocabulary: [])
        await router.feed(audio(amplitude: 0.2))
        await gate.release()
        await #expect(throws: (any Error).self) { try await abandoned.value }
        let text = try await router.finish()
        #expect(text == "bravo")
    }
}
