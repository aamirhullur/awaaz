import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import AwaazStore
import AwaazWriting
import Foundation
import os

// ADR 0013 D85
nonisolated enum Replay {
    struct Target: Sendable {
        let bundleID: String?
        let name: String
    }

    // ADR 0013 D86
    @concurrent
    static func run(
        file: URL, settings: Settings, target: Target, screenFile: URL? = nil
    ) async -> Int32 {
        let locale = settings.locale ?? .current
        let id = UUID()
        let startedAt = Date.now
        do {
            // ADR 0007 D33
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

    // ADR 0013 D87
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

    // ADR 0013 D88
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
                // ADR 0013 D89
                fflush(stdout)
            }
        }
        return 0
    }

    private struct Heard {
        let text: String
        let seconds: Double
        let finish: Duration
        let sinceRelease: Duration?
        let medianWordLag: Double?
    }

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
            // ADR 0013 D90
            if CommandLine.arguments.contains("--streaming-only") {
                await recognizer.setWholeTake(false)
            }
            // ADR 0013 D91
            await recognizer.setRollingPass(CommandLine.arguments.contains("--rolling"))
            await recognizer.warmUp()
            let updates = try await recognizer.start(locale: locale, vocabulary: [])
            // ADR 0013 D92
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
            // ADR 0013 D93
            let arguments = CommandLine.arguments
            let tail = arguments.firstIndex(of: "--release-tail")
                .flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
            let releaseAt = tail.map { samples.count - Int($0 / 1000 * SpeechAudio.sampleRate) }
            var releasedAt: ContinuousClock.Instant?
            // ADR 0013 D94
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
                // ADR 0013 D95
                if realtime { try await Task.sleep(for: .milliseconds(20)) }
            }
            // ADR 0013 D96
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

    // ADR 0013 D97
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

    private static func samples(of file: URL) throws -> [Float] {
        let input = try AVAudioFile(forReading: file)
        var samples = TakeSamples(takeID: UUID())
        try forEachBuffer(of: input) { samples.append($0) }
        return samples.finish()
    }

    // ADR 0013 D98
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
