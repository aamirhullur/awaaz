import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import Foundation
import os

// ADR 0013 D83
nonisolated enum ListenCheck {
    @concurrent
    static func run(
        seconds: Double, takes: Int = 1, settings: Settings, saveTo url: URL?
    ) async -> Int32 {
        let locale = settings.locale ?? .current
        let unified = EnglishModels.recognizer
        // ADR 0013 D84
        await unified?.warmUp()
        let recognizer = RoutedRecognizer(apple: AppleSpeechRecognizer(), unified: unified)
        var code: Int32 = 0
        for take in 1...max(takes, 1) {
            if take > 1 { try? await Task.sleep(for: .seconds(3)) }
            let numbered = url.map {
                takes > 1
                    ? $0.deletingPathExtension().appendingPathExtension(
                        "\(take).\($0.pathExtension)")
                    : $0
            }
            code = max(
                code,
                await listen(
                    seconds: seconds,
                    device: AudioDevices.pick(priority: settings.microphonePriority),
                    locale: locale, saveTo: numbered, recognizer: recognizer))
        }
        return code
    }

    @concurrent
    private static func listen(
        seconds: Double, device: AudioDevice?, locale: Locale, saveTo url: URL?,
        recognizer: RoutedRecognizer
    ) async -> Int32 {
        let capture = MicrophoneCapture()
        do {
            let updates = try await recognizer.start(locale: locale, vocabulary: [])
            let results = Task { for try await _ in updates {} }
            let pressed = ContinuousClock.now
            let stream = try await capture.start(device: device)
            let running = (ContinuousClock.now - pressed).milliseconds
            let pump = AudioPump(
                takeID: UUID(), recognizer: recognizer, audioURL: url, pressedAt: pressed
            ) { _ in }
            let pumping = Task { await pump.run(stream) }
            try await Task.sleep(for: .seconds(seconds))
            await capture.stop()
            let audio = await pumping.value
            let heard = try await recognizer.finish()
            results.cancel()
            print("microphone: \(device?.name ?? "default") (\(device?.transport ?? .other))")
            print("capture running: \(running) ms after the start")
            print("captured: \(Double(audio.samples.count) / 16_000) s")
            print("heard: \(heard)")
            if let recording = audio.recording {
                print("recording: \(recording.url.path(percentEncoded: false))")
            }
            if let failure = capture.failure {
                print("capture failure: \(failure)")
                return 1
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data("listen failed: \(error)\n".utf8))
            return 1
        }
    }
}
