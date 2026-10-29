import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import Foundation
import os

/// `--listen <seconds>`: the microphone path end to end, with no hotkey, preview or paste. It
/// opens the microphone a take would use (a Bluetooth headset with its bridge), records for that
/// long, and prints how fast capture started, what the recognizer a take in its language uses
/// heard, and where the recording went when `--listen-save <m4a>` asks for one. `--listen-takes <n>`
/// listens that many times, three seconds apart, each saved with its number: a headset starts
/// differently in a process that has opened it before, as every take but an app's first does.
/// Nothing is stored, so it can run beside the app, on any microphone, AirPods included:
/// `open -n -W --stdout /tmp/listen.txt dist/Awaaz.app --args --listen 5`.
nonisolated enum ListenCheck {
    /// Returns the process exit code.
    @concurrent
    static func run(
        seconds: Double, takes: Int = 1, settings: Settings, saveTo url: URL?
    ) async -> Int32 {
        let locale = settings.locale ?? .current
        let unified = UnifiedRecognizer.bundled
        // A take starts only on loaded models: the check waits for them, as the app does.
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
