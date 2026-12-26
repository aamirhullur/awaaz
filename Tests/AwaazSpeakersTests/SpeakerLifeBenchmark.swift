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
}
