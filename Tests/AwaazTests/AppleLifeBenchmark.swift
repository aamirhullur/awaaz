import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Speech
import Testing

private nonisolated func fixed(_ duration: Duration) -> String {
    String(format: "%.1f", duration / .milliseconds(1))
}

@Suite(
    .serialized,
    .enabled(
        if: ProcessInfo.processInfo.environment["AWAAZ_BENCH_LIFE"]?.hasPrefix("apple") == true))
nonisolated struct AppleLifeBenchmark {
    static let clock = ContinuousClock()
    static let environment = ProcessInfo.processInfo.environment
    static let name = environment["AWAAZ_BENCH_LIFE"] ?? ""

    static func say(_ text: String) { print("BENCH life \(name) | \(text)") }

    static func speech(_ path: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: URL(filePath: path))
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData)[0]
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    static var options: SpeechAnalyzer.Options? {
        if name.contains("lingering") {
            return SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering)
        }
        if name.contains("process") || name.contains("ready") {
            return SpeechAnalyzer.Options(
                priority: .userInitiated, modelRetention: .processLifetime)
        }
        return nil
    }

    @concurrent
    static func take(
        _ label: String, _ recognizer: AppleSpeechRecognizer, _ locale: Locale, _ samples: [Float]
    ) async throws {
        let pressed = clock.now
        let updates = try await recognizer.start(locale: locale, vocabulary: ["Kessel", "kettle"])
        let started = clock.now
        let shown = Task.detached { () -> ContinuousClock.Instant? in
            var first: ContinuousClock.Instant?
            do {
                for try await update in updates where first == nil && !update.text.isEmpty {
                    first = ContinuousClock.now
                }
            } catch {}
            return first
        }
        let step = 1600
        for start in stride(from: 0, to: samples.count, by: step) {
            let end = min(start + step, samples.count)
            try await Task.sleep(
                until: pressed + .seconds(Double(end) / 16_000), clock: .continuous)
            let buffer = try #require(
                AVAudioPCMBuffer(
                    pcmFormat: CaptureStream.format,
                    frameCapacity: AVAudioFrameCount(end - start)))
            buffer.frameLength = AVAudioFrameCount(end - start)
            for offset in 0..<(end - start) {
                buffer.floatChannelData![0][offset] = samples[start + offset]
            }
            await recognizer.feed(
                CapturedBuffer(
                    buffer: buffer,
                    time: AVAudioTime(sampleTime: AVAudioFramePosition(start), atRate: 16_000),
                    level: AudioLevel(measuring: buffer)))
        }
        let released = clock.now
        let text = try await recognizer.finish()
        let answered = clock.now
        let first = await shown.value
        say(
            "\(label): start returned in \(fixed(started - pressed)) ms, first word shown \(first.map { fixed($0 - pressed) } ?? "never") ms after the press, text \(fixed(answered - released)) ms after release, \(text.split(separator: " ").count) words"
        )
    }

    static func prepare(_ locale: Locale) async throws {
        guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            return
        }
        let transcriber = SpeechTranscriber(
            locale: resolved, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let began = clock.now
        try await analyzer.prepareToAnalyze(in: format)
        say("prepared before the first press in \(fixed(clock.now - began)) ms")
        await analyzer.cancelAndFinishNow()
    }

    @Test func takes() async throws {
        let supported = await SpeechTranscriber.supportedLocales.count
        let installed = await SpeechTranscriber.installedLocales.count
        Self.say(
            "transcriber available \(SpeechTranscriber.isAvailable), \(supported) locales, \(installed) installed"
        )
        for (code, path) in [
            ("de_DE", Self.environment["AWAAZ_BENCH_SPEECH_DE"]),
            ("en_US", Self.environment["AWAAZ_BENCH_SPEECH"]),
        ] {
            let locale = Locale(identifier: code)
            guard let path, FileManager.default.fileExists(atPath: path) else {
                Self.say("\(code): no speech file")
                continue
            }
            do {
                Self.say("\(code): status \(await SpeechAssets.status(locale: locale))")
                let began = Self.clock.now
                try await SpeechAssets.install(locale: locale)
                Self.say("\(code): installed in \(fixed(Self.clock.now - began)) ms")
                if Self.name.contains("ready") { try await Self.prepare(locale) }
                let speech = try Self.speech(path)
                let recognizer = AppleSpeechRecognizer(options: Self.options)
                for run in 1...6 {
                    try await Self.take(
                        "\(code) take \(run), 4 s", recognizer, locale, Array(speech[..<64_000]))
                }
                for run in 1...4 {
                    try await Self.take(
                        "\(code) short take \(run), 1 s", recognizer, locale,
                        Array(speech[..<16_000]))
                }
                try await Task.sleep(for: .seconds(20))
                try await Self.take(
                    "\(code) take after 20 s idle", recognizer, locale, Array(speech[..<64_000]))
            } catch {
                Self.say("\(code): failed, \(error)")
            }
        }
    }
}
