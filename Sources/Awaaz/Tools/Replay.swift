import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import AwaazStore
import AwaazWriting
import Foundation
import os

/// `--replay <audio file>`: the whole pipeline on a file with no microphone, hotkey or paste.
/// Transcribes with the engine a live take in its language uses, shapes, writes, prints the
/// final text to stdout and stores the take with the audio re-encoded by the same recorder a
/// live take uses, and its level trace, so the pipeline can be checked headlessly and models
/// compared on the same audio. `--replay-app <bundle id>` writes as if into that app, with its
/// profile; `--screen-text <file>` gives the take that file as the text on screen, for its
/// screen words.
nonisolated enum Replay {
    /// The app a replay pretends to dictate into.
    struct Target: Sendable {
        let bundleID: String?
        let name: String
    }

    /// Runs the pipeline and returns the process exit code. An English file is heard by Unified
    /// as a take is, when the build has its models; any other by Apple's recognizer.
    @concurrent
    static func run(
        file: URL, settings: Settings, target: Target, screenFile: URL? = nil
    ) async -> Int32 {
        let locale = settings.locale ?? .current
        let id = UUID()
        let startedAt = Date.now
        do {
            // The app may be recording into the scratch folder right now: leave it be.
            let opened = try await StoreOpener.open(sweepsScratch: false)
            let vocabulary = try opened.store.vocabulary()
            let raw: String
            if UnifiedRecognizer.hears(locale), let unified = EnglishModels.recognizer {
                guard
                    let heard = await hear(
                        file: file, with: unified, locale: locale, realtime: false, latency: nil)
                else { return 1 }
                raw = heard.text
            } else {
                raw = try await AppleSpeechRecognizer().transcribe(file: file, locale: locale)
            }
            guard !raw.isEmpty else {
                Logger.app.notice(
                    "replay \(id, privacy: .public) heard nothing in \(file.lastPathComponent)"
                )
                FileHandle.standardError.write(Data("nothing heard\n".utf8))
                return 0
            }
            let (audio, levels, _) = try transcode(
                file, into: StoreOpener.scratchDirectory(in: opened.store.directory), take: id)
            defer { try? FileManager.default.removeItem(at: audio.url) }
            let heard =
                DictionaryMatcher.applies(to: locale)
                ? DictionaryMatcher(
                    words: vocabulary.words, replacements: vocabulary.replacements,
                    screen: screenFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                        .map(ScreenWords.init(text:)) ?? ScreenWords()
                ).correct(raw) : raw
            let shaped = Shaper(
                replacements: vocabulary.replacements, snippets: vocabulary.snippets
            )
            .shape(heard, mode: .dictate)
            let context = TakeContext(
                appBundleID: target.bundleID, appName: target.name,
                windowTitle: file.lastPathComponent, startedAt: startedAt)
            let profile = AppProfileResolver(profiles: AppProfile.defaults)
                .profile(for: target.bundleID)
            let request = WriteRequest(
                shaped: shaped, mode: .dictate, profile: profile, context: context,
                vocabulary: vocabulary.words)
            var final = ""
            for try await token in PassthroughWriter().write(request) {
                final += token
            }
            print(final)
            let record = TakeRecord(
                id: id, startedAt: startedAt, durationMs: Int((audio.duration * 1000).rounded()),
                rawText: raw, finalText: final, mode: .dictate, appBundleID: target.bundleID,
                appName: target.name, windowTitle: file.lastPathComponent, levels: levels)
            try opened.store.save(record, audio: audio.url)
            Logger.app.info(
                "replay \(id, privacy: .public) stored with \(opened.custody.rawValue, privacy: .public) custody: \(raw.count) raw characters, \(final.count) final"
            )
            return 0
        } catch {
            Logger.app.error("replay \(id, privacy: .public) failed: \(error)")
            FileHandle.standardError.write(Data("replay failed: \(error)\n".utf8))
            return 1
        }
    }

    /// `--transcribe <audio file>`: the raw transcript of the file, nothing shaped, written or
    /// stored, through the chosen engine, locale and vocabulary hints, for comparing what the
    /// writer would receive from the same speech.
    @concurrent
    static func transcribe(
        file: URL, locale: Locale, engine: AppleSpeechRecognizer.FilePassEngine,
        vocabulary: [String]
    ) async -> Int32 {
        do {
            let raw = try await AppleSpeechRecognizer().transcribe(
                file: file, locale: locale, engine: engine, vocabulary: vocabulary)
            print(raw)
            return 0
        } catch {
            FileHandle.standardError.write(Data("transcribe failed: \(error)\n".utf8))
            return 1
        }
    }

    /// `--transcribe <file> --engine unified`: the file through Parakeet Unified as a live take
    /// hears it, in 100 ms buffers, printing the finished text and, on standard error, how long
    /// the finish after the last buffer took.
    static func transcribeUnified(
        file: URL, locale: Locale, realtime: Bool, latency: UnifiedLatency?,
        updatesFile: URL? = nil
    ) async -> Int32 {
        guard let recognizer = EnglishModels.recognizer else {
            FileHandle.standardError.write(
                Data("transcribe failed: this build has no Unified models\n".utf8))
            return 1
        }
        guard
            let heard = await hear(
                file: file, with: recognizer, locale: locale, realtime: realtime, latency: latency,
                updatesFile: updatesFile)
        else { return 1 }
        print(heard.text)
        return 0
    }

    /// `--transcribe-list <file>`: each audio file named in `list`, one path a line, through one
    /// Unified recognizer in turn, as the takes of a session reuse its loaded models. Prints one
    /// JSON line per file with its path, text and timings: the take's length in seconds, the
    /// finish after its last buffer in ms, the wait since its release (with `--release-tail`)
    /// and the median lag of its live words, for the hold bench.
    static func transcribeUnifiedList(
        list: URL, locale: Locale, realtime: Bool, latency: UnifiedLatency?
    ) async -> Int32 {
        guard let recognizer = EnglishModels.recognizer,
            let paths = try? String(contentsOf: list, encoding: .utf8)
        else {
            FileHandle.standardError.write(
                Data("transcribe failed: no Unified models or no list\n".utf8))
            return 1
        }
        for path in paths.split(separator: "\n").map(String.init) where !path.isEmpty {
            guard
                let heard = await hear(
                    file: URL(filePath: path), with: recognizer, locale: locale, realtime: realtime,
                    latency: latency)
            else { return 1 }
            var row: [String: Any] = [
                "file": path, "text": heard.text, "take_s": heard.seconds,
                "finish_ms": heard.finish.milliseconds,
            ]
            if let since = heard.sinceRelease {
                row["since_release_ms"] = since.milliseconds
            }
            if let lag = heard.medianWordLag {
                row["word_lag_ms"] = Int(lag * 1000)
            }
            if let data = try? JSONSerialization.data(withJSONObject: row) {
                print(String(decoding: data, as: UTF8.self))
                // Each row reaches a file as it is made, so a run cut short keeps its takes.
                fflush(stdout)
            }
        }
        return 0
    }

    /// What one file through Unified gave: its text and how long the finish took.
    private struct Heard {
        let text: String
        /// The audio's length.
        let seconds: Double
        /// From the last buffer to the text.
        let finish: Duration
        /// From the release (`--release-tail`) to the text.
        let sinceRelease: Duration?
        /// The median lag of the live words, when the take showed any.
        let medianWordLag: Double?
    }

    /// One file through `recognizer`, nil when it failed (the reason on standard error).
    private static func hear(
        file: URL, with recognizer: UnifiedRecognizer, locale: Locale, realtime: Bool,
        latency: UnifiedLatency?, updatesFile: URL? = nil
    ) async -> Heard? {
        do {
            let samples = try samples(of: file)
            if let latency {
                await recognizer.setLatency(latency)
            }
            await recognizer.setShowsTail(updatesFile != nil)
            // `--streaming-only` leaves the whole-take pass out, to compare a take with and
            // without it. A take starts only on loaded models: the first file waits for them,
            // as a session has them.
            if CommandLine.arguments.contains("--streaming-only") {
                await recognizer.setWholeTake(false)
            }
            // `--rolling` hears a long take whole as it goes, Dev's lab setting.
            await recognizer.setRollingPass(CommandLine.arguments.contains("--rolling"))
            await recognizer.warmUp()
            let updates = try await recognizer.start(locale: locale, vocabulary: [])
            // `--updates <file>`: every preview update as a JSON line, seconds since the first
            // buffer with the committed words and the greyed tail, for tuning the early words.
            let began = ContinuousClock.now
            let recording = Task {
                var lines = ""
                for try await update in updates {
                    let seconds = (ContinuousClock.now - began).seconds
                    let row: [String: Any] = [
                        "t": seconds, "c": update.committed, "v": update.volatile,
                        "p": update.volatileConfidence.map { Double($0) },
                    ]
                    if let data = try? JSONSerialization.data(withJSONObject: row) {
                        lines += String(decoding: data, as: UTF8.self) + "\n"
                    }
                }
                return lines
            }
            // `--release-tail <ms>` lets the key go that long before the audio ends, as a take
            // hears on past its release, and reports the wait from there; `--no-head-start`
            // keeps the recognizer from being told, to compare.
            let arguments = CommandLine.arguments
            let tail = arguments.firstIndex(of: "--release-tail")
                .flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
            let releaseAt = tail.map { samples.count - Int($0 / 1000 * SpeechAudio.sampleRate) }
            var releasedAt: ContinuousClock.Instant?
            // 20 ms buffers, as capture delivers them.
            let chunk = Int(SpeechAudio.sampleRate / 50)
            var start = 0
            while start < samples.count {
                if let releaseAt, releasedAt == nil, start >= releaseAt {
                    releasedAt = .now
                    if !CommandLine.arguments.contains("--no-head-start") {
                        await recognizer.released()
                    }
                }
                let slice = Array(samples[start..<min(start + chunk, samples.count)])
                guard
                    let pcm = AVAudioPCMBuffer(
                        pcmFormat: CaptureStream.format,
                        frameCapacity: AVAudioFrameCount(slice.count)),
                    let channel = pcm.floatChannelData?[0]
                else { break }
                pcm.frameLength = AVAudioFrameCount(slice.count)
                slice.withUnsafeBufferPointer {
                    channel.update(from: $0.baseAddress!, count: slice.count)
                }
                let time = AVAudioTime(
                    sampleTime: AVAudioFramePosition(start), atRate: SpeechAudio.sampleRate)
                await recognizer.feed(
                    CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm)))
                start += chunk
                // `--realtime` paces the buffers as a microphone does, so the finish measured
                // is the one a person waits for after release.
                if realtime { try await Task.sleep(for: .milliseconds(20)) }
            }
            // `--release-tail 0`: the key goes with the last buffer, as capture ends at the
            // release when the voice settled before it.
            if releaseAt != nil, releasedAt == nil {
                releasedAt = .now
                if !CommandLine.arguments.contains("--no-head-start") {
                    await recognizer.released()
                }
            }
            let released = ContinuousClock.now
            let text = try await recognizer.finish()
            let done = ContinuousClock.now
            if let updatesFile, let lines = try? await recording.value {
                try lines.write(to: updatesFile, atomically: true, encoding: .utf8)
            }
            FileHandle.standardError.write(Data("finish \(done - released)\n".utf8))
            if let releasedAt {
                FileHandle.standardError.write(
                    Data("since release \(done - releasedAt)\n".utf8))
            }
            let lags = await recognizer.lastWordLags.sorted()
            return Heard(
                text: text, seconds: Double(samples.count) / SpeechAudio.sampleRate,
                finish: done - released, sinceRelease: releasedAt.map { done - $0 },
                medianWordLag: lags.isEmpty ? nil : lags[lags.count / 2])
        } catch {
            FileHandle.standardError.write(Data("transcribe failed: \(error)\n".utf8))
            return nil
        }
    }

    /// `--export-takes <folder>`: every take decrypted into `folder` as the Takes page's Export
    /// writes them, for checking the engines on real speech without the window. Prints the
    /// folder written.
    @concurrent
    static func exportTakes(to folder: URL) async -> Int32 {
        do {
            let opened = try await StoreOpener.open(sweepsScratch: false)
            let ids = try opened.store.takes(limit: 10_000).map(\.id)
            let target = try Exporter(store: opened.store).export(ids: ids, to: folder)
            print(target.path(percentEncoded: false))
            return 0
        } catch {
            FileHandle.standardError.write(Data("export failed: \(error)\n".utf8))
            return 1
        }
    }

    /// The file as a take's samples: mono Float32 at its rate, empty when the conversion failed.
    private static func samples(of file: URL) throws -> [Float] {
        let input = try AVAudioFile(forReading: file)
        var samples = TakeSamples(takeID: UUID())
        try forEachBuffer(of: input) { samples.append($0) }
        return samples.finish()
    }

    /// Re-encodes the file to the history format with the recorder a live take uses, into
    /// `scratch`, cuts its level into the 80 ms buckets a live take stores, and keeps its
    /// samples. A failure part way removes the partial recording.
    private static func transcode(
        _ file: URL, into scratch: URL, take id: UUID
    ) throws -> (RecordedAudio, [UInt8], [Float]) {
        let input = try AVAudioFile(forReading: file)
        let url = scratch.appending(path: "replay-\(UUID().uuidString).m4a")
        var finished = false
        defer {
            if !finished { try? FileManager.default.removeItem(at: url) }
        }
        var recorder = try TakeRecorder(url: url, sourceFormat: input.processingFormat)
        var bucketer = LevelBucketer(duration: Brand.Timing.meterBucket.seconds)
        var levels: [UInt8] = []
        var samples = TakeSamples(takeID: id)
        try forEachBuffer(of: input) { buffer in
            try recorder.append(buffer)
            samples.append(buffer)
            levels += bucketer.add(buffer).map {
                LevelHistory.storedLevel(Brand.Panel.tracePoint(rms: $0))
            }
        }
        try recorder.finish()
        finished = true
        return (RecordedAudio(url: url, duration: recorder.duration), levels, samples.finish())
    }

    /// Reads the file a tenth of a second at a time, in its processing format.
    private static func forEachBuffer(
        of input: AVAudioFile, _ body: (AVAudioPCMBuffer) throws -> Void
    ) throws {
        let frames = AVAudioFrameCount(input.processingFormat.sampleRate / 10)
        while input.framePosition < input.length {
            guard
                let buffer = AVAudioPCMBuffer(
                    pcmFormat: input.processingFormat, frameCapacity: frames)
            else { break }
            try input.read(into: buffer, frameCount: frames)
            guard buffer.frameLength > 0 else { break }
            try body(buffer)
        }
    }
}
