import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization
import Testing

// ADR 0002 D131
@Suite(.serialized) struct AppleSpeechRecognizerTests {
    static let locale = Locale(identifier: "en-US")

    private final class Outcome: Sendable {
        private let value = Mutex<String?>(nil)
        func set(_ text: String) { value.withLock { $0 = text } }
        func get() -> String? { value.withLock { $0 } }
    }

    static func modelInstalled() async -> Bool {
        await SpeechAssets.status(locale: locale) == .installed
    }

    private func finish(
        _ recognizer: AppleSpeechRecognizer, within seconds: Double
    ) async
        -> String?
    {
        let outcome = Outcome()
        Task { outcome.set((try? await recognizer.finish()) ?? "threw") }
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline {
            if let text = outcome.get() { return text }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    private func silence(milliseconds: Int) -> CapturedBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let frames = AVAudioFrameCount(48 * milliseconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: 48_000),
            level: AudioLevel(measuring: buffer))
    }

    @Test(.enabled { await AppleSpeechRecognizerTests.modelInstalled() })
    func finishWithoutAudioReturnsNothingAtOnce() async throws {
        let recognizer = AppleSpeechRecognizer()
        _ = try await recognizer.start(locale: Self.locale, vocabulary: [])
        #expect(await finish(recognizer, within: 30) == "")
    }

    @Test(.enabled { await AppleSpeechRecognizerTests.modelInstalled() })
    func finishAfterSilenceReturnsNothing() async throws {
        let recognizer = AppleSpeechRecognizer()
        _ = try await recognizer.start(locale: Self.locale, vocabulary: [])
        await recognizer.feed(silence(milliseconds: 300))
        #expect(await finish(recognizer, within: 30) == "")
    }

    @Test(.enabled { await AppleSpeechRecognizerTests.modelInstalled() })
    func aSecondSessionStartsAfterAnEmptyOne() async throws {
        let recognizer = AppleSpeechRecognizer()
        _ = try await recognizer.start(locale: Self.locale, vocabulary: [])
        #expect(await finish(recognizer, within: 30) == "")
        _ = try await recognizer.start(locale: Self.locale, vocabulary: [])
        await recognizer.cancel()
    }
}
