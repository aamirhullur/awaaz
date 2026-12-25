import AVFAudio
import AwaazSpeech
@preconcurrency import CoreML
import Foundation
import Testing

@testable import AwaazParakeet

@Suite(
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH_UNIFIED"] != nil))
struct StartupModelBenchmark {
    static let clock = ContinuousClock()
    static let folder = URL(
        filePath: ProcessInfo.processInfo.environment["AWAAZ_BENCH_UNIFIED"] ?? "/")

    @Test func loading() async throws {
        let folder = Self.folder
        for round in 1...2 {
            let recognizer = UnifiedRecognizer(modelsDirectory: folder)
            let started = Self.clock.now
            async let warmed: Void = recognizer.warmUp()
            for await state in await recognizer.readinessUpdates() where state == .ready { break }
            let ready = Self.clock.now - started
            await warmed
            Self.say("round \(round), warmUp: takes allowed after", ready)
            Self.say("round \(round), warmUp: all models warm after", Self.clock.now - started)
        }
        for round in 1...2 {
            let live = LiveUnifiedEngine(config: UnifiedLatency.standard.config)
            Self.say(
                "round \(round), live engine load",
                try await Self.clock.measure { try await live.loadModels(from: folder) })
            for window in 1...3 {
                try await live.appendAudio(try Self.sound(seconds: 2))
                Self.say(
                    "round \(round), live engine 2 s of audio, call \(window)",
                    try await Self.clock.measure { try await live.processBufferedAudio() })
            }
            let whole = WholeUnifiedEngine()
            Self.say(
                "round \(round), whole engine load",
                try await Self.clock.measure { try await whole.loadModels(from: folder) })
            for run in 1...2 {
                Self.say(
                    "round \(round), whole engine 1 s of silence, run \(run)",
                    try await Self.clock.measure {
                        _ = try await whole.transcribe([Float](repeating: 0, count: 16_000))
                    })
            }
        }
        let names = ModelNames.ParakeetUnified.self
        let streaming = try #require(
            LiveUnifiedEngine.streamingEncoder(
                in: folder, contextSuffix: UnifiedLatency.standard.config.contextSuffix))
        let decoder = folder.appending(path: names.decoderFile)
        let joint = folder.appending(path: names.jointDecisionFile)
        for round in 1...2 {
            Self.say(
                "round \(round), part streaming encoder",
                try await Self.clock.measure {
                    try await Self.load(streaming.url, streaming.function, .cpuAndNeuralEngine)
                })
            Self.say(
                "round \(round), part decoder",
                try await Self.clock.measure { try await Self.load(decoder, nil, .cpuOnly) })
            Self.say(
                "round \(round), part joint",
                try await Self.clock.measure { try await Self.load(joint, nil, .cpuOnly) })
            Self.say(
                "round \(round), part tokenizer",
                try Self.clock.measure {
                    _ = try Tokenizer(vocabPath: folder.appending(path: names.vocab))
                })
            Self.say(
                "round \(round), candidate encoder, decoder and joint side by side",
                try await Self.clock.measure {
                    async let one: Void = Self.load(
                        streaming.url, streaming.function, .cpuAndNeuralEngine)
                    async let two: Void = Self.load(decoder, nil, .cpuOnly)
                    async let three: Void = Self.load(joint, nil, .cpuOnly)
                    _ = try await (one, two, three)
                })
        }
    }

    @Test func settling() async throws {
        let home = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-settle-\(UUID().uuidString)/model")
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        for launch in 1...4 {
            Self.say(
                "settle, launch \(launch)",
                Self.clock.measure { _ = ModelHome.settle(Self.folder, into: home) })
        }
    }

    @concurrent
    private static func load(_ url: URL, _ function: String?, _ units: MLComputeUnits) async throws
    {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        if let function { configuration.functionName = function }
        _ = try await MLModel.load(contentsOf: url, configuration: configuration)
    }

    private static func sound(seconds: Double) throws -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(seconds * SpeechAudio.sampleRate)
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: SpeechAudio.sampleRate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for index in 0..<Int(frames) {
            buffer.floatChannelData?[0][index] = sinf(Float(index) * 0.05) * 0.2
        }
        return buffer
    }

    private static func say(_ name: String, _ duration: Duration) {
        let (seconds, attoseconds) = duration.components
        print(
            "BENCH model | \(name) | \(String(format: "%.1f", Double(seconds) * 1000 + Double(attoseconds) / 1e15)) ms"
        )
    }
}
