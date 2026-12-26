import AVFAudio
@preconcurrency import CoreML
import Darwin
import Foundation
import Testing

@testable import AwaazSpeakers

private func ms(_ duration: Duration) -> String {
    String(format: "%.1f", duration / .milliseconds(1))
}

private func footprint() -> String {
    var info = rusage_info_v4()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return String(format: "%.1f MB", Double(info.ri_phys_footprint) / 1e6)
}

@Suite(
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH_LIFE"] != nil))
struct SpeakerLifeBenchmark {
    static let clock = ContinuousClock()
    static let name = ProcessInfo.processInfo.environment["AWAAZ_BENCH_LIFE"] ?? ""
    static func say(_ text: String) { print("BENCH life \(name) | \(text)") }

    @concurrent
    private static func load(_ folder: URL, _ file: String, _ units: MLComputeUnits) async throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        _ = try MLModel(
            contentsOf: folder.appending(path: file + ".mlmodelc"), configuration: configuration)
    }

    static func speech() throws -> [Float] {
        let path = try #require(ProcessInfo.processInfo.environment["AWAAZ_BENCH_SPEECH"])
        let file = try AVAudioFile(forReading: URL(filePath: path))
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData)[0]
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    @Test(.enabled(if: SpeakerLifeBenchmark.name.hasPrefix("speakers")))
    func meetings() async throws {
        let folder = try #require(Fixture.models)
        let speech = try Self.speech()
        for meeting in 1...4 {
            let pass = SpeakerPass(models: folder)
            for piece in 0..<6 {
                let samples = (0..<160_000).map { speech[(piece * 160_000 + $0) % speech.count] }
                let took = try await Self.clock.measure {
                    try await pass.add(samples, at: Double(piece) * 10)
                }
                Self.say(
                    "meeting \(meeting), 10 s piece \(piece + 1): \(ms(took)) ms, \(pass.windows) windows, holds models \(pass.holdsModels), footprint \(footprint())"
                )
            }
            let took = try await Self.clock.measure { _ = try await pass.finish() }
            Self.say("meeting \(meeting), finish: \(ms(took)) ms, footprint \(footprint())")
        }
        for round in 1...5 {
            let one = try await Self.clock.measure {
                try await Self.load(folder, "Segmentation", .cpuAndNeuralEngine)
                try await Self.load(folder, "Embedding", .cpuAndNeuralEngine)
                try await Self.load(folder, "PldaRho", .cpuAndNeuralEngine)
                try await Self.load(folder, "FBank", .cpuOnly)
            }
            let together = try await Self.clock.measure {
                async let a: Void = Self.load(folder, "Segmentation", .cpuAndNeuralEngine)
                async let b: Void = Self.load(folder, "Embedding", .cpuAndNeuralEngine)
                async let c: Void = Self.load(folder, "PldaRho", .cpuAndNeuralEngine)
                async let d: Void = Self.load(folder, "FBank", .cpuOnly)
                _ = try await (a, b, c, d)
            }
            Self.say(
                "round \(round), four models one after another \(ms(one)) ms, at the same time \(ms(together)) ms"
            )
        }
    }

    private static func inUse() -> String {
        var found = malloc_statistics_t()
        malloc_zone_statistics(nil, &found)
        return String(format: "%.1f MB in use", Double(found.size_in_use) / 1e6)
    }

    private static func now() -> String { "footprint \(footprint()), \(inUse())" }

    static func call(_ name: String, minutes: Int, gap: Duration?) async throws {
        let speech = try Self.speech()
        let pass = SpeakerPass(models: try #require(Fixture.models))
        Self.say("\(name) begins, \(now())")
        for piece in 0..<(minutes * 6) {
            let samples = (0..<160_000).map { speech[(piece * 160_000 + $0) % speech.count] }
            try await pass.add(samples, at: Double(piece) * 10)
            if let gap { try await Task.sleep(for: gap) }
            if piece % (minutes * 3 / 2) == minutes * 3 / 2 - 1 {
                Self.say("\(name), \((piece + 1) / 6) min: \(now())")
            }
        }
        let sorting = try await pass.finish()
        let sum = sorting.centroids.joined().reduce(0.0) { $0 + Double($1) }
        Self.say(
            "\(name) heard \(sorting.speakers) voices, \(sorting.spans.count) spans, centroids sum \(sum)"
        )
        Self.say("\(name) finished, \(now())")
        try await Task.sleep(for: .seconds(4))
        Self.say("\(name), 4 s after its finish, \(now())")
    }

    private static func predict(
        _ model: MLModel, _ input: any MLFeatureProvider, times: Int, pooled: Bool
    ) throws {
        for _ in 0..<times {
            if pooled {
                try autoreleasepool { _ = try model.predictionNow(from: input, options: .init()) }
            } else {
                _ = try model.predictionNow(from: input, options: .init())
            }
        }
    }

    @Test(.enabled(if: SpeakerLifeBenchmark.name.hasPrefix("memory")))
    func memory() async throws {
        let folder = try #require(Fixture.models)
        if Self.name.contains("paced") {
            for number in 1...3 {
                try await Self.call("paced call \(number)", minutes: 4, gap: .milliseconds(250))
            }
        } else if Self.name.contains("long") {
            for number in 1...2 {
                try await Self.call("long call \(number)", minutes: 20, gap: nil)
            }
        } else {
            let models = try await SpeakerModels.load(from: folder)
            for (name, model) in [
                ("segmentation", models.segmentationModel), ("filter bank", models.fbankModel),
                ("embedding", models.embeddingModel), ("PLDA", models.pldaRhoModel),
            ] {
                var features: [String: MLFeatureValue] = [:]
                for (key, about) in model.modelDescription.inputDescriptionsByName {
                    let shape = try #require(about.multiArrayConstraint).shape
                    let array = try MLMultiArray(shape: shape, dataType: .float32)
                    array.withUnsafeMutableBytes { bytes, _ in
                        _ = memset(bytes.baseAddress!, 0, bytes.count)
                    }
                    features[key] = MLFeatureValue(multiArray: array)
                }
                let input = try MLDictionaryFeatureProvider(dictionary: features)
                for pooled in [true, false, true] {
                    let before = Self.now()
                    try Self.predict(model, input, times: 60, pooled: pooled)
                    let after = Self.now()
                    try await Task.sleep(for: .seconds(1))
                    Self.say(
                        "\(name), 60 runs, own pool \(pooled): \(before) to \(after), a second later \(Self.now())"
                    )
                }
            }
        }
        guard let flag = ProcessInfo.processInfo.environment["AWAAZ_BENCH_HEAP"] else { return }
        try Data("\(getpid())".utf8).write(to: URL(filePath: flag), options: .atomic)
        for _ in 0..<400 where FileManager.default.fileExists(atPath: flag) {
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
