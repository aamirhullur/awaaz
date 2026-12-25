import AVFAudio
import Accelerate
import AppKit
import AwaazAudio
import AwaazCore
import AwaazSpeech
@preconcurrency import CoreML
import Darwin
import Foundation
import SwiftUI
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazParakeet
@testable import AwaazWriting

nonisolated private final class BenchCount: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}

nonisolated private final class BenchEncoder: WindowEncoding {
    let runs: BenchCount

    init(runs: BenchCount) { self.runs = runs }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        let encoded = try MLMultiArray(shape: [1, 1, 84], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = 84
        runs.add()
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

nonisolated private final class BenchDecoder: WindowDecoding {
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        [0, 3].map {
            UnifiedRnntDecoder.Emission(
                token: 0, frame: globalFrameOffset + frameRange.lowerBound + $0, prob: 1)
        }
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        let empty = try! MLMultiArray(shape: [1], dataType: .float32)
        return UnifiedRnntDecoder.Snapshot(token: 0, h: empty, c: empty)
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) {}
    func reset() throws {}
}

private actor BenchWhole: WholeTakeHearing {
    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        let seconds = Double(samples.count) / 16_000
        let timings = stride(from: 0.1, to: max(seconds - 0.4, 0.2), by: 0.4).map {
            TokenTiming(token: " word", tokenId: 0, startTime: $0, endTime: $0 + 0.2, confidence: 1)
        }
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: timings.map(\.token).joined(), tokenTimings: timings)
    }
}

extension OffscreenUI {
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct TakePipelineBenchmark {
        nonisolated static let clock = ContinuousClock()
        static let locale = Locale(identifier: "en_US")
        static let lexicon = [
            "please", "move", "the", "garden", "meeting", "to", "friday", "and", "tell", "marlow",
            "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch.",
            "We", "could", "also", "paint", "a", "small", "kettle", "near", "window",
        ]

        static func transcript(_ count: Int) -> String {
            (0..<count).map { lexicon[($0 * 7 + $0 / 28) % lexicon.count] }.joined(separator: " ")
        }

        nonisolated static func ms(_ duration: Duration) -> Double { duration / .milliseconds(1) }

        nonisolated static func say(_ name: String, _ times: [Duration]) {
            let sorted = times.sorted()
            guard let last = sorted.last else { return }
            print(
                "BENCH \(name): median \(String(format: "%.3f", ms(sorted[sorted.count / 2]))) ms, worst \(String(format: "%.3f", ms(last))) ms, n \(times.count)"
            )
        }

        static func repeated(_ count: Int, _ body: () throws -> Void) rethrows -> [Duration] {
            try (0..<count).map { _ in try clock.measure(body) }
        }

        static func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1000
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1000
        }

        nonisolated static func voice(_ seconds: Double) -> [Float] {
            (0..<Int(seconds * 16_000)).map { index in
                let quiet = (index / 1600) % 8 == 7
                return (quiet ? 0.0005 : 0.2) * sin(Float(index % 16_000) * 0.0785)
            }
        }

        static func dictionary(_ entries: Int) -> DictionaryMatcher {
            let heads = ["Zor", "Quil", "Bram", "Tev", "Ost", "Wex", "Fen", "Jub", "Kel", "Nim"]
            let tails = ["vane", "tik", "loma", "rith", "dax", "mere", "polis", "gard", "wyn"]
            let words = (0..<entries).map {
                heads[$0 % 10] + tails[($0 / 10) % 9]
                    + ["", "ra", "bo", "li", "su", "ne", "ko"][($0 / 90) % 7]
                    + ($0 >= 630 ? "\($0 / 630)" : "")
            }
            return DictionaryMatcher(words: words)
        }

        @Test func liveWordsOnTheMainThread() {
            for entries in [30, 300, 2000] {
                let matcher = Self.dictionary(entries)
                for count in [8, 150, 1500, 3000, 9000] where entries == 300 || count == 1500 {
                    let text = Self.transcript(count)
                    Self.say(
                        "live dictionary correct, \(count) words, \(entries) entries",
                        Self.repeated(count > 2000 ? 5 : 15) { _ = matcher.correct(text) })
                }
            }
            for count in [8, 150, 1500, 3000, 9000] {
                var shown = PreviewText()
                let motion = Brand.Motion.textFirm
                let text = Self.transcript(count)
                Self.say(
                    "live preview words, \(count) words",
                    Self.repeated(15) {
                        shown.show(
                            committed: text, volatile: "", at: .now, firm: motion,
                            arrive: Brand.Motion.textArrive)
                    })
            }
        }

        @Test func shapingAtRelease() {
            let matcher = Self.dictionary(300)
            let shaper = Shaper(replacements: [], snippets: [])
            for count in [8, 150, 1500, 9000] {
                let text = Self.transcript(count)
                Self.say(
                    "release shape, \(count) words",
                    Self.repeated(5) {
                        _ = shaper.shapedWithProvenance(
                            text, mode: .dictate, locale: Self.locale, dictionary: matcher)
                    })
                let shaped = shaper.shapedWithProvenance(
                    text, mode: .dictate, locale: Self.locale, dictionary: matcher)
                Self.say(
                    "release spoken list check, \(count) words",
                    Self.repeated(5) {
                        _ = SpokenLists.laidOut(shaped, mode: .dictate, locale: Self.locale)
                    })
            }
        }

        @Test func thePillWithALongTake() async throws {
            try await UIWorld.run(seeded: false) { _ in
                for count in [8, 90, 150, 750, 1500, 3000] {
                    let model = PreviewModel()
                    model.autoHides = false
                    model.phase = .listening
                    model.setTranscript(committed: Self.transcript(count), volatile: "")
                    model.isPresented = true
                    let size = Offscreen.Size.fixed(
                        CGSize(width: Brand.Panel.cardWidth + 48, height: 260))
                    Offscreen.host(
                        PreviewView(model: model).padding(24), size: size, appearance: .dark
                    ) { host in
                        var updates: [Duration] = []
                        for step in 1...6 {
                            let text = Self.transcript(count + step * 2)
                            updates.append(
                                Self.clock.measure {
                                    model.setTranscript(committed: text, volatile: "")
                                    RunLoop.main.run(until: Date())
                                    host.layoutSubtreeIfNeeded()
                                    host.displayIfNeeded()
                                })
                        }
                        Self.say("pill new words, \(count) words", updates)
                        let before = Self.cpu()
                        let started = Self.clock.now
                        var turns = 0
                        while Self.clock.now - started < .seconds(1) {
                            RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60))
                            host.layoutSubtreeIfNeeded()
                            host.displayIfNeeded()
                            turns += 1
                        }
                        let wall = Self.ms(Self.clock.now - started)
                        print(
                            "BENCH pill at rest, \(count) words: \(Int(Self.cpu() - before)) ms CPU in \(Int(wall)) ms, \(turns) turns"
                        )
                    }
                }
            }
        }

        static func fastLoudest(_ samples: [Float]) -> Float {
            samples.withUnsafeBufferPointer { all in
                guard let base = all.baseAddress else { return -.infinity }
                var loudest: Float = 0
                for start in stride(from: 0, to: all.count, by: 1600) {
                    var power: Float = 0
                    vDSP_measqv(
                        base + start, 1, &power, vDSP_Length(min(1600, all.count - start)))
                    loudest = max(loudest, power)
                }
                return loudest > 0 ? 10 * log10(loudest) : -.infinity
            }
        }

        @Test func scansAtRelease() {
            for seconds in [3.0, 60, 600, 3600] {
                let samples = Self.voice(seconds)
                let count = seconds > 1000 ? 5 : 11
                Self.say(
                    "release loudest scan, \(Int(seconds)) s",
                    Self.repeated(count) {
                        _ = AudioLevel.loudestWindow(of: samples, sampleRate: 16_000)
                    })
                Self.say(
                    "candidate vDSP loudest scan, \(Int(seconds)) s",
                    Self.repeated(count) { _ = Self.fastLoudest(samples) })
                Self.say(
                    "release quiet tail check, \(Int(seconds)) s",
                    Self.repeated(count) {
                        _ = UnifiedRecognizer.isQuiet(
                            samples[(samples.count - 1600)...],
                            after: samples[..<(samples.count - 1600)])
                    })
            }
        }

        @Test func aWholeTakeOnFakeModels() async throws {
            let folder = FileManager.default.temporaryDirectory.appending(
                path: "awaaz-take-bench-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(
                at: folder.appending(
                    path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
                withIntermediateDirectories: true)
            let vocab = folder.appending(path: "vocab.json")
            try Data(#"{"0": "\u2581alpha"}"#.utf8).write(to: vocab)
            for seconds in [3.0, 60, 600, 1200, 3600] {
                let runs = BenchCount()
                let recognizer = UnifiedRecognizer(
                    modelsDirectory: folder,
                    loadLive: { @concurrent _, latency in
                        try LiveUnifiedEngine(
                            config: latency.config, encoder: BenchEncoder(runs: runs),
                            decoder: BenchDecoder(), vocab: vocab)
                    }, loadWhole: { @concurrent _ in BenchWhole() })
                await recognizer.setRollingPass(true)
                await recognizer.warmUp()
                let updates = try await recognizer.start(locale: Self.locale, vocabulary: [])
                let shown = Task.detached {
                    var count = 0
                    for try await _ in updates { count += 1 }
                    return count
                }
                let samples = Self.voice(seconds)
                let expected = Int((seconds - 1.2) / 0.56)
                let started = Self.clock.now
                let cpu = Self.cpu()
                for start in FileFeed.starts(in: samples) {
                    guard let buffer = FileFeed.buffer(of: samples, from: start) else { break }
                    await recognizer.feed(buffer)
                }
                while runs.value < expected, Self.clock.now - started < .seconds(120) {
                    try await Task.sleep(for: .milliseconds(2))
                }
                try await Task.sleep(for: .milliseconds(50))
                let live = Self.clock.now - started
                let used = Self.cpu() - cpu
                let released = Self.clock.now
                await recognizer.released()
                let head = Self.clock.now - released
                let text = try await recognizer.finish()
                let done = Self.clock.now - released
                await recognizer.untilPutAway()
                let count = try await shown.value
                print(
                    "BENCH take on fake models, \(Int(seconds)) s: live \(Int(Self.ms(live))) ms wall, \(Int(used)) ms CPU, \(runs.value) windows, \(count) updates, released \(String(format: "%.1f", Self.ms(head))) ms, release to text \(String(format: "%.1f", Self.ms(done))) ms, \(text.count) characters"
                )
            }
        }

        @Test func melAndRecorder() throws {
            for (name, window, valid) in [
                ("live 6.72 s", 107_520, 107_520), ("whole 15 s", 240_000, 240_000),
                ("whole 15 s holding 3 s", 240_000, 48_000),
            ] {
                let mel = UnifiedMelExtractor(windowSamples: window)
                var samples = Self.voice(Double(window) / 16_000)
                for index in valid..<max(valid, samples.count) { samples[index] = 0 }
                Self.say(
                    "mel \(name)",
                    try Self.repeated(21) {
                        _ = try mel.features(window: samples, validCount: valid)
                    })
            }
            let url = FileManager.default.temporaryDirectory.appending(
                path: "awaaz-bench-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: url) }
            let samples = Self.voice(600)
            var recorder: TakeRecorder?
            var appends: [Duration] = []
            for start in FileFeed.starts(in: samples) {
                guard let buffer = FileFeed.buffer(of: samples, from: start) else { break }
                if recorder == nil {
                    recorder = try TakeRecorder(url: url, sourceFormat: buffer.buffer.format)
                }
                appends.append(try Self.clock.measure { try recorder?.append(buffer) })
            }
            Self.say("m4a append of one 20 ms buffer", appends)
            Self.say(
                "m4a close after 600 s", [try Self.clock.measure { try recorder?.finish() }])
        }

        @Test func theRealModel() async throws {
            let environment = ProcessInfo.processInfo.environment
            guard let model = environment["AWAAZ_BENCH_MODEL"],
                let spoken = environment["AWAAZ_BENCH_SPEECH"]
            else {
                print("BENCH no model given")
                return
            }
            let directory = URL(filePath: model)
            let speech = try FileFeed.samples(of: URL(filePath: spoken))
            print("BENCH speech \(speech.count / 16_000) s")
            try await Self.split(directory, speech)
            let recognizer = UnifiedRecognizer(modelsDirectory: directory)
            await recognizer.setRollingPass(true)
            await recognizer.warmUp()
            for seconds in [3, 3, 3, 3, 20, 20, 60] {
                let end = min(seconds * 16_000, speech.count)
                let samples = Array(speech[..<end])
                let updates = try await recognizer.start(locale: Self.locale, vocabulary: [])
                let shown = Task.detached { for try await _ in updates {} }
                let releaseAt = samples.count - 1600
                var released: ContinuousClock.Instant?
                let began = Self.clock.now
                for start in FileFeed.starts(in: samples) {
                    try await Task.sleep(
                        until: began + .seconds(Double(start) / 16_000), clock: .continuous)
                    if released == nil, start >= releaseAt {
                        released = Self.clock.now
                        await recognizer.released()
                    }
                    guard let buffer = FileFeed.buffer(of: samples, from: start) else { break }
                    await recognizer.feed(buffer)
                }
                let ended = Self.clock.now
                let text = try await recognizer.finish()
                let now = Self.clock.now
                let pasted = await recognizer.lastPasted
                await recognizer.untilPutAway()
                try await shown.value
                print(
                    "BENCH real take \(samples.count / 16_000) s: release to audio end \(Int(Self.ms(ended - (released ?? ended)))) ms, finish \(Int(Self.ms(now - ended))) ms, release to text \(Int(Self.ms(now - (released ?? ended)))) ms, put away \(Int(Self.ms(Self.clock.now - now))) ms, \(pasted?.rawValue ?? "none"), \(text.count) characters"
                )
            }
        }

        private nonisolated static func split(_ directory: URL, _ speech: [Float]) async throws {
            let names = ModelNames.ParakeetUnified.self
            let neural = MLModelConfiguration()
            neural.computeUnits = .cpuAndNeuralEngine
            let plain = MLModelConfiguration()
            plain.computeUnits = .cpuOnly
            let config = UnifiedLatency.standard.config
            let whole = try await MLModel.load(
                contentsOf: directory.appending(path: names.offlineEncoderFile(precision: .int8)),
                configuration: neural)
            let streaming = try #require(
                LiveUnifiedEngine.streamingEncoder(
                    in: directory, contextSuffix: UnifiedLatency.standard.rawValue))
            let named = MLModelConfiguration()
            named.computeUnits = .cpuAndNeuralEngine
            if let function = streaming.function { named.functionName = function }
            let live = try await MLModel.load(contentsOf: streaming.url, configuration: named)
            let decoder = try UnifiedRnntDecoder(
                decoderModel: try await MLModel.load(
                    contentsOf: directory.appending(path: names.decoderFile), configuration: plain),
                jointDecisionModel: try await MLModel.load(
                    contentsOf: directory.appending(path: names.jointDecisionFile),
                    configuration: plain), config: config)
            for (name, encoder, window, valid) in [
                ("whole pass, 3 s", whole, 240_000, 48_000),
                ("whole pass, 14.9 s", whole, 240_000, 238_400),
                ("live window", live, config.windowSamples, config.windowSamples),
            ] {
                let extractor = UnifiedMelExtractor(windowSamples: window)
                var samples = [Float](repeating: 0, count: window)
                for index in 0..<min(valid, speech.count) { samples[index] = speech[index] }
                var mels: [Duration] = []
                var encodes: [Duration] = []
                var decodes: [Duration] = []
                var tokens = 0
                for round in 0..<9 {
                    let started = clock.now
                    let (mel, length) = try extractor.features(window: samples, validCount: valid)
                    let featured = clock.now
                    let output = try await encoder.prediction(
                        from: UnifiedEncoderFeatureProvider(mel: mel, melLength: length))
                    let encoded = clock.now
                    let array = try #require(
                        output.featureValue(for: "encoder")?.multiArrayValue)
                    let frames = try #require(
                        output.featureValue(for: "encoder_length")?.multiArrayValue)[0].intValue
                    try decoder.reset()
                    let range = window == 240_000 ? 0..<frames : max(0, frames - 14)..<(frames - 7)
                    tokens = try decoder.decode(encoded: array, frameRange: range).count
                    guard round > 0 else { continue }
                    mels.append(featured - started)
                    encodes.append(encoded - featured)
                    decodes.append(clock.now - encoded)
                }
                say("\(name): mel", mels)
                say("\(name): encoder", encodes)
                say("\(name): decode \(tokens) tokens", decodes)
            }
        }
    }
}
