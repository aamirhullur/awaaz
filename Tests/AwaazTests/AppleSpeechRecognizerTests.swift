import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization
import Testing

/// Live checks against the installed speech model, skipped where it is not installed. A short
/// tap of the hotkey once hung the app for good: the analyzer's results never end when it was
/// fed nothing, so `finish` is raced against a deadline here instead of awaited. The deadline
/// tells a hang from a slow finish, so it is long: a passing finish returns long before it, and
/// a loaded Mac or a sanitizer run can take many seconds over the model's real work.
@Suite(.serialized) struct AppleSpeechRecognizerTests {
    static let locale = Locale(identifier: "en-US")

    private final class Outcome: Sendable {
        private let value = Mutex<String?>(nil)
        func set(_ text: String) { value.withLock { $0 = text } }
        func get() -> String? { value.withLock { $0 } }
    }

    /// The model is installed on the Mac; a test is skipped, visibly, where it is not.
    static func modelInstalled() async -> Bool {
        await SpeechAssets.status(locale: locale) == .installed
    }

    /// The text `finish` returns within `seconds`, "threw" if it threw, nil if it never returned.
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
