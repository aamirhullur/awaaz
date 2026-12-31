import AVFAudio
import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D29
@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil
            && ProcessInfo.processInfo.environment["AWAAZ_END_SORT_BENCH"] == "1",
        "set AWAAZ_SPEAKER_MODELS and AWAAZ_END_SORT_BENCH=1 to measure the end sort"))
struct EndSortBenchTests {
    typealias Bench = LiveVoicesBenchTests

    enum Channel: String, CaseIterable {
        case clean
        case opus
        case phone

        var steps: [(arguments: [String], suffix: String)] {
            switch self {
            case .clean: []
            case .opus:
                [
                    (["-f", "caff", "-d", "opus@16000", "-b", "16000"], "caf"),
                    (["-f", "WAVE", "-d", "LEF32@16000"], "wav"),
                ]
            case .phone:
                [
                    (["-f", "WAVE", "-d", "ulaw@8000"], "wav"),
                    (["-f", "WAVE", "-d", "LEF32@16000"], "wav"),
                ]
            }
        }
    }

    struct Setting {
        let name: String
        let config: OfflineDiarizerConfig
    }

    static let six = [
        "Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi", "Eli": "Kathy",
        "Fay": "Moira",
    ]

    // ADR 0016 D31
    static let scenes = [
        Bench.Scene(
            name: "four", seconds: 300,
            voices: ["Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi"], seed: 4),
        Bench.Scene(name: "six", seconds: 360, voices: six, seed: 6),
        Bench.Scene(name: "six long", seconds: 900, voices: six, seed: 16),
        Bench.Scene(
            name: "two", seconds: 180, voices: ["Ana": "Samantha", "Bo": "Daniel"], seed: 2),
        Bench.Scene(
            name: "three", seconds: 240,
            voices: ["Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen"], seed: 3),
        Bench.Scene(
            name: "lead", seconds: 360,
            voices: ["Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi"],
            weights: ["Ana": 12], turns: ["Ana": [2, 3, 4, 5], "Bo": [1], "Cy": [1], "Dee": [1]],
            seed: 21),
        Bench.Scene(
            name: "uneven", seconds: 480,
            voices: six.merging(["Gus": "Fred"]) { first, _ in first },
            weights: ["Ana": 8, "Bo": 5, "Cy": 3, "Dee": 2, "Eli": 1, "Fay": 1, "Gus": 1],
            seed: 22),
        Bench.Scene(
            name: "short", seconds: 100,
            voices: ["Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen"], seed: 23),
        Bench.Scene(
            name: "short five", seconds: 110,
            voices: [
                "Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi", "Eli": "Kathy",
            ],
            seed: 24),
    ]

    static let settings = [0.07, 0.1, 0.15, 0.2].map { fa in
        let shipped = OfflineDiarizerConfig.default
        return fa == shipped.Fa
            ? Setting(name: "shipped 0.6 Fa \(fa) Fb 0.8", config: shipped)
            : Setting(
                name: "Fa \(fa)",
                config: OfflineDiarizerConfig(
                    clusteringThreshold: shipped.clusteringThreshold, Fa: fa, Fb: shipped.Fb))
    }

    static func show(_ line: String) {
        print(line)
        fflush(stdout)
    }

    static func through(
        _ channel: Channel, _ audio: [Float], in folder: URL
    ) async throws
        -> [Float]?
    {
        guard !channel.steps.isEmpty else { return audio }
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1,
                interleaved: false))
        var input = folder.appending(path: "\(channel.rawValue)-call.wav")
        do {
            let file = try AVAudioFile(
                forWriting: input, settings: format.settings, commonFormat: .pcmFormatFloat32,
                interleaved: false)
            let buffer = try #require(
                AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.count)))
            buffer.frameLength = AVAudioFrameCount(audio.count)
            let samples = try #require(buffer.floatChannelData)[0]
            audio.withUnsafeBufferPointer {
                samples.update(from: $0.baseAddress!, count: audio.count)
            }
            try file.write(from: buffer)
        }
        for (index, step) in channel.steps.enumerated() {
            let output = folder.appending(path: "\(channel.rawValue)-\(index).\(step.suffix)")
            let ran = try await ChildProcess.run(
                URL(filePath: "/usr/bin/afconvert"),
                step.arguments + [
                    input.path(percentEncoded: false), output.path(percentEncoded: false),
                ])
            guard ran.succeeded else {
                Self.show("BENCH | afconvert for \(channel.rawValue) failed: \(ran.report)")
                return nil
            }
            input = output
        }
        let read = try AVAudioFile(
            forReading: input, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard read.processingFormat.sampleRate == 16_000,
            let buffer = AVAudioPCMBuffer(
                pcmFormat: read.processingFormat, frameCapacity: AVAudioFrameCount(read.length))
        else { return nil }
        try read.read(into: buffer)
        let samples = try #require(buffer.floatChannelData)[0]
        var out = Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
        if out.count < audio.count { out += [Float](repeating: 0, count: audio.count - out.count) }
        return Array(out.prefix(audio.count))
    }

    static func findings(
        of call: Bench.Call, audio: [Float], models: OfflineDiarizerModels
    )
        async throws -> (findings: [WindowAnalysis], end: Double)
    {
        var feeder = Bench.Feeder(models: models)
        for line in call.lines {
            let first = Int(line.start * 16_000)
            let last = min(Int(line.end * 16_000), audio.count)
            guard first < last else { continue }
            try await feeder.add(Array(audio[first..<last]), at: line.start)
        }
        try await feeder.run(final: true)
        return (feeder.findings, Double(feeder.feed.received) / Double(WindowFeed.sampleRate))
    }

    static func person(
        of speaker: Int, heardIn window: WindowAnalysis, among lines: [Bench.Line]
    ) -> String? {
        let bit = UInt8(1) << speaker
        guard let first = window.mask.firstIndex(of: bit),
            let last = window.mask.lastIndex(of: bit)
        else { return nil }
        let start = window.offset + Double(first) * window.frameDuration
        let end = window.offset + Double(last + 1) * window.frameDuration
        var said: [String: Double] = [:]
        for line in lines where line.end > start && line.start < end {
            guard line.said.count == 1 else { return nil }
            said[line.speaker, default: 0] += min(line.end, end) - max(line.start, start)
        }
        let total = said.values.reduce(0, +)
        guard total > 0, let top = said.max(by: { $0.value < $1.value }), top.value >= 0.9 * total
        else { return nil }
        return top.key
    }

    static func unit(_ vector: [Double]) -> [Double] {
        let norm = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return norm > 0 ? vector.map { $0 / norm } : vector
    }

    static func distance(_ a: [Double], _ b: [Double]) -> Double {
        1 - zip(unit(a), unit(b)).reduce(0) { $0 + $1.0 * $1.1 }
    }

    static func separation(_ findings: [WindowAnalysis], lines: [Bench.Line]) -> String {
        var byPerson: [String: [[Double]]] = [:]
        for window in findings {
            for voice in window.voices {
                guard let person = person(of: voice.speaker, heardIn: window, among: lines)
                else { continue }
                byPerson[person, default: []].append(unit(voice.embedding.map(Double.init)))
            }
        }
        let embeddings = findings.reduce(0) { $0 + $1.voices.count }
        let people = byPerson.keys.sorted()
        let centroids = people.map { person in
            let vectors = byPerson[person] ?? []
            return unit(
                (0..<(vectors.first?.count ?? 0)).map { index in
                    vectors.reduce(0) { $0 + $1[index] }
                })
        }
        var counted = 0
        var nearestRight = 0
        var within = 0.0
        for (index, person) in people.enumerated() {
            for vector in byPerson[person] ?? [] {
                counted += 1
                within += distance(vector, centroids[index])
                let nearest = centroids.indices.min {
                    distance(vector, centroids[$0]) < distance(vector, centroids[$1])
                }
                if nearest == index { nearestRight += 1 }
            }
        }
        var between: [Double] = []
        for first in centroids.indices {
            for second in centroids.indices where second > first {
                between.append(distance(centroids[first], centroids[second]))
            }
        }
        let closest = between.min() ?? 0
        let mean = between.isEmpty ? 0 : between.reduce(0, +) / Double(between.count)
        return
            "\(counted) of \(embeddings) embeddings from one person, \(nearestRight) nearest their own person's centroid, mean distance to it \(Bench.format(counted > 0 ? within / Double(counted) : 0)), between people closest \(Bench.format(closest)) mean \(Bench.format(mean))"
    }

    static func stages(
        _ findings: [WindowAnalysis], setting: Setting, models: OfflineDiarizerModels
    )
        throws -> String
    {
        let voices = findings.flatMap(\.voices)
        let embeddings = voices.map { $0.embedding.map(Double.init) }
        guard embeddings.count >= 2 else { return "fewer than 2 embeddings" }
        let initial = try AHCClustering().cluster(
            embeddingFeatures: embeddings, threshold: setting.config.clusteringThreshold)
        let (gamma, pi) = VBxClustering.refine(
            rhoFeatures: voices.map(\.rho), initialClusters: initial, psi: models.pldaPsi,
            config: setting.config)
        let nearest = Set(
            voices.indices.map { voice in
                let row = Array(gamma[voice * pi.count..<(voice + 1) * pi.count])
                return pi.indices.max { row[$0] < row[$1] }
            })
        let sizes = Dictionary(grouping: initial, by: { $0 }).values.map(\.count).sorted(by: >)
        return
            "AHC \(Set(initial).count) clusters (largest \(sizes.prefix(8).map(String.init).joined(separator: " "))), VBx keeps \(pi.count(where: { $0 > 1e-7 })), assigns \(nearest.count)"
    }

    @Test func measureTheEndSort() async throws {
        let models = try await SpeakerModels.load(from: try #require(Fixture.models))
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "end-sort-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        Self.show(
            "BENCH | call | channel | setting | voices | lines right vs script | lines per voice | clustering stages"
        )
        for scene in Self.scenes {
            guard let call = try await Bench.make(scene, in: folder) else {
                Issue.record("the bench could not make the \(scene.name) call")
                continue
            }
            let lines = call.lines
            Self.show(
                "BENCH | \(call.name) | \(lines.count) lines, \(Set(lines.map(\.speaker)).count) people, \(Bench.format(Double(call.audio.count) / 16_000)) s"
            )
            for channel in Channel.allCases {
                guard let audio = try await Self.through(channel, call.audio, in: folder) else {
                    Issue.record(
                        "the bench could not put the \(scene.name) call through \(channel)")
                    continue
                }
                let began = Bench.clock.now
                let (findings, end) = try await Self.findings(
                    of: call, audio: audio, models: models)
                let work = (Bench.clock.now - began) / .seconds(1)
                Self.show(
                    "BENCH | \(call.name) | \(channel.rawValue) | \(findings.count) windows, \(findings.reduce(0) { $0 + $1.voices.count }) embeddings in \(Bench.format(work)) s | \(Self.separation(findings, lines: lines))"
                )
                for setting in Self.settings {
                    let sorting = SpeakerSorting(
                        try OfflineDiarizerManager.cluster(
                            findings, psi: models.pldaPsi, config: setting.config),
                        until: end)
                    let labels = lines.map { sorting.speaker(from: $0.start, to: $0.end) }
                    let perVoice = Dictionary(grouping: labels.compactMap { $0 }, by: { $0 })
                        .values.map(\.count).sorted(by: >)
                    let stages = try Self.stages(findings, setting: setting, models: models)
                    Self.show(
                        "BENCH | \(call.name) | \(channel.rawValue) | \(setting.name) | \(sorting.speakers) voices | \(Bench.right(lines, labels)) | \(perVoice.map(String.init).joined(separator: " ")) | \(stages)"
                    )
                }
            }
        }
    }
}
