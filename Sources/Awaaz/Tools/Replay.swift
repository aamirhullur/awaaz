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
    // ADR 0013 D86
    @concurrent
    static func run(
        file: URL, settings: Settings, bundleID: String?, appName: String, screenFile: URL?,
        store: HeadlessStore
    ) async throws {
        let locale = settings.locale ?? .current
        let id = UUID()
        let startedAt = Date.now
        do {
            // ADR 0007 D33
            let opened = try await store.open()
            // ADR 0012 D75
            let rules = try await opened.store.onQueue { store in try Self.rules(in: store) }
            let raw: String
            if UnifiedRecognizer.hears(locale), let unified = EnglishModels.recognizer {
                raw = try await hear(file: file, with: unified, locale: locale).text
            } else {
                raw = try await AppleSpeechRecognizer().transcribe(
                    file: file, locale: locale, vocabulary: rules.vocabulary.words)
            }
            guard !raw.isEmpty else {
                Logger.app.notice(
                    "replay \(id, privacy: .public) heard nothing in \(file.lastPathComponent)"
                )
                Quit.complain("nothing heard")
                return
            }
            let (audio, levels) = try transcode(
                file, into: StoreOpener.scratchDirectory(in: opened.store.directory))
            defer { try? FileManager.default.removeItem(at: audio.url) }
            let final = text(
                raw, rules: rules, locale: locale,
                screen: screenFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                    .map(ScreenWords.init(text:)) ?? ScreenWords())
            print(final)
            let record = TakeRecord(
                id: id, startedAt: startedAt, durationMs: Int((audio.duration * 1000).rounded()),
                rawText: raw, finalText: final, mode: .dictate, appBundleID: bundleID,
                appName: appName, windowTitle: file.lastPathComponent, levels: levels)
            let url = audio.url
            try await opened.store.onQueue { store in try store.save(record, audio: url) }
            Logger.app.info(
                "replay \(id, privacy: .public) stored with \(opened.custody.rawValue, privacy: .public) custody: \(raw.count) raw characters, \(final.count) final"
            )
        } catch {
            Logger.app.error("replay \(id, privacy: .public) failed: \(error)")
            throw error
        }
    }

    // ADR 0013 D444
    static func rules(in store: TakeStore) throws -> TextRules {
        TextRules(
            vocabulary: try store.vocabulary(),
            reach: TextRules.reach(try store.replacementRecords()))
    }

    // ADR 0013 D444
    static func text(
        _ raw: String, rules: TextRules, locale: Locale, screen: ScreenWords
    ) -> String {
        rules.take(
            raw, mode: .dictate, locale: locale,
            dictionary: rules.dictionary(for: locale, screen: screen, expandsSnippets: true)
        ).text
    }

    // ADR 0013 D87
    @concurrent
    static func transcribe(
        file: URL, locale: Locale, engine: AppleSpeechRecognizer.FilePassEngine,
        vocabulary: [String]
    ) async throws {
        print(
            try await AppleSpeechRecognizer().transcribe(
                file: file, locale: locale, engine: engine, vocabulary: vocabulary))
    }

    static func transcribeUnified(
        file: URL, locale: Locale, realtime: Bool, latency: UnifiedLatency?, updatesFile: URL?
    ) async throws {
        guard let recognizer = EnglishModels.recognizer else {
            throw Quit.JobFailure(message: "transcribe failed: this build has no Unified models")
        }
        let heard = try await hear(
            file: file, with: recognizer, locale: locale, realtime: realtime, latency: latency,
            updatesFile: updatesFile)
        print(heard.text)
    }

    // ADR 0013 D88
    static func transcribeUnifiedList(
        list: URL, locale: Locale, realtime: Bool, latency: UnifiedLatency?
    ) async throws {
        guard let recognizer = EnglishModels.recognizer,
            let paths = try? String(contentsOf: list, encoding: .utf8)
        else {
            throw Quit.JobFailure(message: "transcribe failed: no Unified models or no list")
        }
        for path in paths.split(separator: "\n").map(String.init) {
            let heard = try await hear(
                file: URL(filePath: path), with: recognizer, locale: locale, realtime: realtime,
                latency: latency)
            var row: [String: Any] = [
                "file": path, "text": heard.text, "take_s": heard.seconds,
                "finish_ms": heard.finish.milliseconds,
            ]
            // ADR 0013 D453
            row["pass"] = heard.pasted?.rawValue
            row["since_release_ms"] = heard.sinceRelease?.milliseconds
            row["word_lag_ms"] = heard.medianWordLag.map { Int($0 * 1000) }
            print(String(decoding: try JSONSerialization.data(withJSONObject: row), as: UTF8.self))
            // ADR 0013 D89
            fflush(stdout)
        }
    }

    private struct Heard {
        let text: String
        let seconds: Double
        let finish: Duration
        let sinceRelease: Duration?
        let medianWordLag: Double?
        let pasted: PastedPass?
    }

    private static func hear(
        file: URL, with recognizer: UnifiedRecognizer, locale: Locale, realtime: Bool = false,
        latency: UnifiedLatency? = nil, updatesFile: URL? = nil
    ) async throws -> Heard {
        let arguments = CommandLine.arguments
        do {
            let samples = try FileFeed.samples(of: file)
            if let latency {
                await recognizer.setLatency(latency)
            }
            await recognizer.setShowsTail(updatesFile != nil)
            // ADR 0013 D90
            if arguments.contains("--streaming-only") {
                await recognizer.setWholeTake(false)
            }
            // ADR 0013 D91
            await recognizer.setRollingPass(arguments.contains("--rolling"))
            // ADR 0013 D453
            if arguments.contains("--whole-take-wait") {
                await recognizer.waitForWholeTake()
            }
            await recognizer.warmUp()
            let updates = try await recognizer.start(locale: locale, vocabulary: [])
            // ADR 0013 D92
            let began = ContinuousClock.now
            let recording = Task {
                var lines = ""
                for try await update in updates {
                    let row: [String: Any] = [
                        "t": (ContinuousClock.now - began).seconds, "c": update.committed,
                        "v": update.volatile, "p": update.volatileConfidence.map { Double($0) },
                    ]
                    let data = try JSONSerialization.data(withJSONObject: row)
                    lines += String(decoding: data, as: UTF8.self) + "\n"
                }
                return lines
            }
            // ADR 0013 D93
            let releaseAt = arguments.argument(after: "--release-tail").flatMap { Double($0) }
                .map { samples.count - Int($0 / 1000 * SpeechAudio.sampleRate) }
            var releasedAt: ContinuousClock.Instant?
            // ADR 0013 D96
            for start in Array(FileFeed.starts(in: samples)) + [samples.count] {
                if let releaseAt, releasedAt == nil, start >= releaseAt {
                    releasedAt = .now
                    if !arguments.contains("--no-head-start") {
                        await recognizer.released()
                    }
                }
                guard start < samples.count,
                    let buffer = FileFeed.buffer(of: samples, from: start)
                else { break }
                await recognizer.feed(buffer)
                // ADR 0013 D95
                if realtime { try await Task.sleep(for: .milliseconds(20)) }
            }
            let released = ContinuousClock.now
            let text = try await recognizer.finish()
            let done = ContinuousClock.now
            if let updatesFile, let lines = try? await recording.value {
                try lines.write(to: updatesFile, atomically: true, encoding: .utf8)
            }
            let sinceRelease = releasedAt.map { done - $0 }
            Quit.complain("finish \(done - released)")
            if let sinceRelease { Quit.complain("since release \(sinceRelease)") }
            let lags = await recognizer.lastWordLags.sorted()
            return Heard(
                text: text, seconds: Double(samples.count) / SpeechAudio.sampleRate,
                finish: done - released, sinceRelease: sinceRelease,
                medianWordLag: lags.isEmpty ? nil : lags[lags.count / 2],
                pasted: await recognizer.lastPasted)
        } catch {
            throw Quit.JobFailure(message: "transcribe failed: \(error)")
        }
    }

    // ADR 0013 D97
    @concurrent
    static func exportTakes(to folder: URL, from store: HeadlessStore) async throws {
        let opened = try await store.open()
        // ADR 0012 D75
        let target = try await opened.store.onQueue { store in
            try Exporter(store: store).export(
                ids: store.takes(limit: 10_000).map(\.id), to: folder)
        }
        print(target.path(percentEncoded: false))
    }

    // ADR 0013 D98
    private static func transcode(
        _ file: URL, into scratch: URL
    ) throws -> (RecordedAudio, [UInt8]) {
        let input = try AVAudioFile(forReading: file)
        let url = scratch.appending(path: "replay-\(UUID().uuidString).m4a")
        do {
            var recorder = try TakeRecorder(url: url, sourceFormat: input.processingFormat)
            var bucketer = LevelBucketer(duration: Brand.Timing.meterBucket.seconds)
            var levels: [UInt8] = []
            try FileFeed.forEachBuffer(of: input) { buffer in
                try recorder.append(buffer)
                levels += bucketer.add(buffer).map {
                    LevelHistory.storedLevel(Brand.Panel.tracePoint(rms: $0))
                }
            }
            try recorder.finish()
            return (RecordedAudio(url: url, duration: recorder.duration), levels)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
