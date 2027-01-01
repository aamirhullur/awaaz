import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import Foundation

// ADR 0013 D83
nonisolated enum ListenCheck {
    @concurrent
    static func run(seconds: Double, takes: Int, settings: Settings, saveTo url: URL?) async throws
    {
        let unified = EnglishModels.recognizer
        // ADR 0013 D84
        await unified?.warmUp()
        let recognizer = RoutedRecognizer(apple: AppleSpeechRecognizer(), unified: unified)
        var failed = false
        for take in 1...takes {
            if take > 1 { try? await Task.sleep(for: .seconds(3)) }
            let numbered = url.map {
                takes > 1
                    ? $0.deletingPathExtension().appendingPathExtension(
                        "\(take).\($0.pathExtension)")
                    : $0
            }
            do {
                let failure = try await listen(
                    seconds: seconds,
                    device: AudioDevices.pick(priority: settings.microphonePriority),
                    locale: settings.locale ?? .current, saveTo: numbered, recognizer: recognizer)
                guard let failure else { continue }
                print("capture failure: \(failure)")
            } catch {
                Quit.complain("listen failed: \(error)")
            }
            failed = true
        }
        if failed { throw Quit.JobFailure(message: nil) }
    }

    @concurrent
    private static func listen(
        seconds: Double, device: AudioDevice?, locale: Locale, saveTo url: URL?,
        recognizer: RoutedRecognizer
    ) async throws -> CaptureError? {
        let capture = MicrophoneCapture()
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
        return capture.failure
    }
}
