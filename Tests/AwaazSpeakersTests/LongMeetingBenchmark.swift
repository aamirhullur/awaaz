import Darwin
import Dispatch
import Foundation
import Synchronization
import Testing

@testable import AwaazSpeakers

@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil && ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct LongMeetingBenchmark {
    static let sizes: [(hours: Double, voices: Int)] = [
        (1, 2), (1, 6), (1, 20), (1.5, 6), (2, 6), (3, 2), (3, 6), (3, 20), (8, 2), (8, 6), (8, 20),
    ]

    @Test func aNarrowerBoundBreaks() throws {
        defer { Old.slackScale = 1 }
        for scale: Float in [1, 0.5, 0.2, 0.1, 0.01, 0.001, 0] {
            Old.slackScale = scale
            let wrong = try OddPoints.all.filter { points in
                let ordered = OrderedLinkage.linkage(
                    points.values, count: points.count, dimension: points.dimension)
                let linkage = try CentroidLinkage.linkage(
                    points.values, count: points.count, dimension: points.dimension)
                return ordered?.map(\.bitPattern) != linkage?.map(\.bitPattern)
            }
            Self.say(
                "bound times \(scale): \(wrong.count) of \(OddPoints.all.count) inputs differ \(wrong.map(\.testDescription))"
            )
        }
    }

    @Test func theEndSort() async throws {
        let models = try await SpeakerModels.load(from: try #require(Fixture.models))
        let plda = PLDATransform(pldaRhoModel: models.pldaRhoModel, psi: models.pldaPsi)
        for size in Self.sizes {
            let (findings, _) = try await MadeUpCall.make(size.hours, size.voices, plda)
            let name =
                "\(size.hours) h, \(size.voices) voices, \(findings.embeddings.count) embeddings"
            let end = size.hours * 3600
            var kept: [String] = []
            for (kind, linkage, reconstruction) in [
                ("before", true, true), ("linkage fix", false, true),
                ("reconstruction fix", true, false), ("both", false, false),
            ] {
                if linkage, size.hours == 8, size.voices != 6 || !reconstruction { continue }
                if linkage, !reconstruction, size.hours > 2 || size.voices != 6 { continue }
                Old.linkage = linkage
                Old.reconstruction = reconstruction
                let runs = linkage ? (size.hours == 1 ? 3 : 1) : size.hours == 8 ? 3 : 5
                try Self.report("\(name) | \(kind)", runs: runs) {
                    let sorting = try Self.sort(findings, models, until: end)
                    kept.append("\(sorting)")
                }
            }
            Self.say("\(name): every sorting the same: \(Set(kept).count == 1) of \(kept.count)")
            Old.linkage = false
            Old.reconstruction = false
            guard size.voices == 6, [1, 3, 8].contains(size.hours) else { continue }
            let load = Load()
            try Self.report("\(name) | both, every core busy", runs: size.hours == 8 ? 1 : 3) {
                _ = try Self.sort(findings, models, until: end)
            }
            if size.hours == 1 {
                Old.linkage = true
                Old.reconstruction = true
                try Self.report("\(name) | before, every core busy", runs: 1) {
                    _ = try Self.sort(findings, models, until: end)
                }
                Old.linkage = false
                Old.reconstruction = false
            }
            if size.hours > 1 {
                try await Self.cancel("\(name), every core busy", findings, models, end, points: 4)
            }
            load.stop()
            if size.hours > 1 {
                try await Self.cancel(name, findings, models, end, points: 10)
            }
        }
    }

    static func sort(
        _ findings: Findings, _ models: OfflineDiarizerModels, until end: Double
    ) throws -> SpeakerSorting {
        let manager = OfflineDiarizerManager(config: .default)
        manager.initialize(models: models)
        return SpeakerSorting(try manager.cluster(findings.prepared), until: end)
    }

    static func cancel(
        _ name: String, _ findings: Findings, _ models: OfflineDiarizerModels, _ end: Double,
        points: Int
    ) async throws {
        let clock = ContinuousClock()
        let began = clock.now
        _ = try sort(findings, models, until: end)
        let whole = clock.now - began
        var tails: [Duration] = []
        for point in 0..<points {
            let after = whole * ((Double(point) + 0.5) / Double(points))
            let task = Task.detached(priority: .userInitiated) {
                try sort(findings, models, until: end)
            }
            try await clock.sleep(for: after)
            let cancelled = clock.now
            task.cancel()
            let result = await task.result
            let tail = clock.now - cancelled
            tails.append(tail)
            var threw = false
            if case .failure = result { threw = true }
            say(
                "\(name) | cancelled at \(ms(after)) of \(ms(whole)): stopped \(ms(tail)) later, threw \(threw)"
            )
        }
        say("\(name) | cancel to stop: \(spread(tails))")
    }

    static func report(_ name: String, runs: Int, _ work: () throws -> Void) throws {
        var walls: [Duration] = []
        var cores: [Double] = []
        var stages: [String: [Duration]] = [:]
        var peak = 0
        for _ in 0..<runs {
            Old.times = [:]
            let base = footprint()
            let sampler = Sampler()
            let cpu = cpuSeconds()
            let began = ContinuousClock.now
            try work()
            walls.append(ContinuousClock.now - began)
            cores.append(cpuSeconds() - cpu)
            peak = max(peak, sampler.stop() - base)
            for (stage, spent) in Old.times { stages[stage, default: []].append(spent) }
        }
        let parts = stages.sorted { $0.key < $1.key }.map { "\($0.key) \(ms(median($0.value)))" }
        say(
            "\(name) | wall \(spread(walls)) | cpu median \(String(format: "%.0f", cores.sorted()[runs / 2] * 1000)) ms | peak added \(peak / 1_000_000) MB | \(parts.joined(separator: ", "))"
        )
    }

    static func say(_ line: String) {
        print("BENCH \(line)")
        fflush(stdout)
    }

    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    static func footprint() -> Int {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Int(info.ri_phys_footprint)
    }

    final class Sampler: Sendable {
        private let on = Atomic<Bool>(true)
        private let most = Atomic<Int>(0)
        private let ended = DispatchSemaphore(value: 0)

        init() {
            let thread = Thread { [self] in
                while on.load(ordering: .relaxed) {
                    let now = footprint()
                    if now > most.load(ordering: .relaxed) { most.store(now, ordering: .relaxed) }
                    usleep(2000)
                }
                ended.signal()
            }
            thread.qualityOfService = .userInteractive
            thread.start()
        }

        func stop() -> Int {
            on.store(false, ordering: .relaxed)
            ended.wait()
            return most.load(ordering: .relaxed)
        }
    }

    final class Load: Sendable {
        private let on = Atomic<Bool>(true)

        init() {
            for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
                let thread = Thread { [self] in while on.load(ordering: .relaxed) {} }
                thread.qualityOfService = .userInitiated
                thread.start()
            }
        }

        func stop() { on.store(false, ordering: .relaxed) }
    }

    static func median(_ durations: [Duration]) -> Duration {
        durations.isEmpty ? .zero : durations.sorted()[durations.count / 2]
    }

    static func spread(_ durations: [Duration]) -> String {
        "median \(ms(median(durations))) worst \(ms(durations.max() ?? .zero)) of \(durations.count)"
    }

    static func ms(_ duration: Duration) -> String {
        String(format: "%.1f ms", duration / .milliseconds(1))
    }
}

enum MadeUpCall {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func normal() -> Float {
            let u = Double.random(in: 1e-12..<1, using: &self)
            let v = Double.random(in: 0..<1, using: &self)
            return Float((-2 * log(u)).squareRoot() * cos(2 * .pi * v))
        }
        mutating func vector(_ length: Float) -> [Float] {
            (0..<256).map { _ in normal() * length / 16 }
        }
    }

    static let frames = 589
    static let frame = 10.0 / 589

    static func make(
        _ hours: Double, _ voices: Int, _ plda: PLDATransform
    ) async throws -> (Findings, (voices: LiveVoices, times: [Duration])) {
        var random = Random(state: UInt64(voices) &* 7919)
        let total = hours * 3600
        let shared = random.vector(0.5)
        let centers = (0..<voices).map { _ in
            zip(shared, random.vector(0.87)).map { $0 + $1 }
        }
        var drift = (0..<voices).map { _ in random.vector(0.55) }
        var turns: [(start: Double, end: Double, voice: Int)] = []
        var at = 0.0
        while at < total {
            let voice = Int.random(in: 0..<voices, using: &random)
            let long = Double.random(in: 1.5..<13, using: &random)
            turns.append((at, min(at + long, total), voice))
            at += long + Double.random(in: -0.4..<1, using: &random)
        }
        var findings = Findings()
        var live = LiveVoices()
        var times: [Duration] = []
        var first = 0
        var window = 0
        let windows = Int(total / 2)
        while window < windows {
            let batch = window..<min(window + 5, windows)
            var weights: [[[Float]]] = []
            var offsets: [Double] = []
            var found: [(chunk: Int, slot: Int, voice: [Float])] = []
            for index in batch {
                let offset = Double(index) * 2
                while first < turns.count, turns[first].end <= offset { first += 1 }
                var slots: [Int: Int] = [:]
                var active = [Int](repeating: 0, count: 3)
                var mask = [[Float]](repeating: [0, 0, 0], count: frames)
                for turn in turns[first...] {
                    guard turn.start < offset + 10 else { break }
                    let slot = slots[turn.voice] ?? slots.count
                    guard slot < 3 else { continue }
                    slots[turn.voice] = slot
                    let from = max(0, Int((turn.start - offset) / frame))
                    let to = min(frames, Int((turn.end - offset) / frame))
                    guard from < to else { continue }
                    for place in from..<to { mask[place][slot] = 1 }
                    active[slot] += to - from
                }
                for (voice, slot) in slots.sorted(by: { $0.value < $1.value })
                where Double(active[slot]) * frame >= 1 {
                    drift[voice] = zip(drift[voice], random.vector(0.55)).map {
                        0.7 * $0 + 0.714 * $1
                    }
                    let odd = Int.random(in: 0..<20, using: &random) == 0
                    let extra = random.vector(odd ? 1.1 : 0)
                    let heard = (0..<256).map { centers[voice][$0] + drift[voice][$0] + extra[$0] }
                    found.append((index - batch.lowerBound, slot, heard))
                }
                weights.append(mask)
                offsets.append(offset)
            }
            let rho = try await plda.transform(found.map(\.voice))
            let analysis = WindowAnalysis(
                SegmentationOutput(
                    logProbs: [], speakerWeights: weights, numChunks: batch.count,
                    numFrames: frames, numSpeakers: 3, chunkOffsets: offsets, frameDuration: frame),
                zip(found, rho).map { item, rho in
                    TimedEmbedding(
                        chunkIndex: item.chunk, speakerIndex: item.slot, startFrame: 0,
                        endFrame: frames, frameWeights: [], startTime: offsets[item.chunk],
                        endTime: offsets[item.chunk] + 10, embedding256: item.voice, rho128: rho)
                })
            findings.keep(analysis)
            let began = ContinuousClock().now
            live.take(analysis)
            times.append((ContinuousClock().now - began) / batch.count)
            window = batch.upperBound
        }
        return (findings, (live, times))
    }
}
