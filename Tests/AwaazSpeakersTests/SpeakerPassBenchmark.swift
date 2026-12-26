import Accelerate
@preconcurrency import CoreML
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AwaazSpeakers

@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil && ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct SpeakerPassBenchmark {
    typealias Bench = LiveVoicesBenchTests

    static let clock = ContinuousClock()
    static let config = OfflineDiarizerConfig.default
    static let window = 160_000
    static let frames = 589
    static let frame = 10.0 / 589

    struct Spent {
        var wall = 0.0
        var cpu = 0.0
        var instructions = 0.0
    }

    struct Batch {
        let audio: FeedAudio
        let windows: [Int]
    }

    struct Played {
        var batches: [Batch] = []
        var skipped = 0
        var end = 0.0
        var windows: [(audio: FeedAudio, offset: Int)] {
            batches.flatMap { batch in batch.windows.map { (batch.audio, $0) } }
        }
    }

    struct Variant {
        var name: String
        var zero = false
        var idle = false
        var shared = false
        var bank = false
    }

    static let everything = Variant(
        name: "all four", zero: true, idle: true, shared: true, bank: true)

    static let variants = [
        Variant(name: "copy of the shipped steps"),
        Variant(name: "no work for silence", zero: true, idle: true),
        Variant(name: "one backbone a window", shared: true),
        Variant(name: "fast filter bank", bank: true),
        Variant(name: "all but the bank", zero: true, idle: true, shared: true),
        everything,
    ]

    static func show(_ line: String) {
        print("BENCH \(line)")
        fflush(stdout)
    }

    static func usage() -> (cpu: Double, instructions: Double) {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double {
            Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
        }
        return (seconds(usage.ru_utime) + seconds(usage.ru_stime), Double(info.ri_instructions))
    }

    static func measure<T>(
        _ spent: inout Spent, _ work: () async throws -> T
    ) async rethrows -> T {
        let before = usage()
        let began = clock.now
        let value = try await work()
        let wall = (clock.now - began) / .seconds(1)
        let after = usage()
        spent.wall += wall
        spent.cpu += after.cpu - before.cpu
        spent.instructions += after.instructions - before.instructions
        return value
    }

    static func play(_ call: Bench.Call) -> Played {
        var feed = WindowFeed(window: config.samplesPerWindow, step: config.samplesPerStep)
        var played = Played()
        func run(final: Bool, until: Int = 0, goesOn: Bool = false) {
            let ready = feed.ready(final: final, silentUntil: until, silenceGoesOn: goesOn)
            if !ready.run.isEmpty {
                played.batches.append(Batch(audio: feed.audio, windows: ready.run))
            }
            feed.advance(past: ready)
        }
        func add(_ samples: [Float], at start: Double) {
            let first = WindowFeed.sample(at: start)
            for slice in feed.slices(of: samples, at: first) {
                run(final: false, until: first, goesOn: samples.isEmpty)
                feed.append(slice)
            }
            run(final: false, until: first, goesOn: samples.isEmpty)
        }
        for (index, line) in call.lines.enumerated() {
            let last = min(Int(line.end * 16_000), call.audio.count)
            let first = Int(line.start * 16_000)
            guard first < last else { continue }
            add(Array(call.audio[first..<last]), at: line.start)
            let next = index + 1 < call.lines.count ? call.lines[index + 1].start : line.end
            for settled in stride(from: line.end + 1, to: next, by: 0.5) {
                add([], at: settled)
            }
        }
        run(final: true)
        played.skipped = feed.skipped
        played.end = Double(feed.received) / 16_000
        return played
    }

    static func samples(_ audio: FeedAudio, _ offset: Int) throws -> [Float] {
        var samples = [Float](repeating: 0, count: window)
        try samples.withUnsafeMutableBufferPointer {
            try audio.copySamples(into: $0.baseAddress!, offset: offset, count: window)
        }
        return samples
    }

    static func isSilent(_ samples: [Float]) -> Bool {
        vDSP.maximumMagnitude(samples) == 0
    }

    static func array(_ rows: [[Float]], shape: [Int]) throws -> MLMultiArray {
        let array = try ANEMemoryUtils.createAlignedArray(
            shape: shape.map { NSNumber(value: $0) }, dataType: .float32)
        let pointer = array.dataPointer.assumingMemoryBound(to: Float.self)
        let stride = array.strides[0].intValue
        for (index, row) in rows.enumerated() {
            row.withUnsafeBufferPointer {
                (pointer + index * stride).update(from: $0.baseAddress!, count: row.count)
            }
        }
        return array
    }

    static func features(
        _ samples: [Float], _ models: OfflineDiarizerModels
    ) throws -> MLMultiArray {
        let input = try array([samples], shape: [1, 1, window])
        let provider = ZeroCopyDiarizerFeatureProvider(
            features: ["audio": MLFeatureValue(multiArray: input)])
        let output = try models.fbankModel.predictionNow(
            from: provider, options: MLPredictionOptions())
        let features = try #require(output.featureValue(for: "fbank_features")?.multiArrayValue)
        recenter(features, samples)
        return features
    }

    static func recenter(_ features: MLMultiArray, _ samples: [Float]) {
        let silent = samples.withUnsafeBufferPointer {
            SilenceAwareFbank.silentFrames(audio: $0, frameCount: 998)
        }
        SilenceAwareFbank.recenter(
            features: features.dataPointer.assumingMemoryBound(to: Float.self), bandCount: 80,
            bandStride: features.strides[2].intValue, frameStride: features.strides[3].intValue,
            silent: silent)
    }

    static func embed(
        _ features: MLMultiArray, _ masks: [[Float]], _ models: OfflineDiarizerModels
    ) throws -> [[Float]] {
        let weights = try array(masks, shape: [masks.count, frames])
        let provider = ZeroCopyDiarizerFeatureProvider(features: [
            "fbank_features": MLFeatureValue(multiArray: features),
            "weights": MLFeatureValue(multiArray: weights),
        ])
        let output = try models.embeddingModel.predictionNow(
            from: provider, options: MLPredictionOptions())
        let found = try #require(output.featureValue(for: "embedding")?.multiArrayValue)
        try #require(found.shape.map(\.intValue) == [masks.count, 256])
        let pointer = found.dataPointer.assumingMemoryBound(to: Float.self)
        let stride = found.strides[0].intValue
        return masks.indices.map { row in
            Array(UnsafeBufferPointer(start: pointer + row * stride, count: 256))
        }
    }

    static func masks(_ weights: [[Float]]) -> [(speaker: Int, mask: [Float])] {
        let crowded = weights.map { row in row.count { $0 > 1e-3 } > 1 }
        var masks: [(speaker: Int, mask: [Float])] = []
        for speaker in 0..<3 {
            let mask = weights.indices.map { crowded[$0] ? 0 : weights[$0][speaker] }
            if vDSP.sum(mask) >= Float(weights.count) * 0.2 { masks.append((speaker, mask)) }
        }
        return masks
    }

    static func analyze(
        _ batch: Batch, _ variant: Variant, _ models: OfflineDiarizerModels, _ bank: FastBank
    ) async throws -> WindowAnalysis {
        var silent: Set<Int> = []
        if variant.zero {
            for offset in batch.windows where isSilent(try samples(batch.audio, offset)) {
                silent.insert(offset)
            }
        }
        let heard = batch.windows.filter { !silent.contains($0) }
        var weights: [Int: [[Float]]] = [:]
        if !heard.isEmpty {
            let output = try await OfflineSegmentationProcessor().process(
                audioSource: batch.audio, segmentationModel: models.segmentationModel,
                config: config, windowOffsets: heard, warmup: false)
            for (offset, found) in zip(heard, output.speakerWeights) { weights[offset] = found }
        }
        let nobody = [[Float]](repeating: [0, 0, 0], count: frames)
        var found: [(chunk: Int, speaker: Int, mask: [Float], voice: [Float])] = []
        for (chunk, offset) in batch.windows.enumerated() where !silent.contains(offset) {
            let masks = Self.masks(weights[offset] ?? nobody)
            if variant.idle, masks.isEmpty { continue }
            let samples = try Self.samples(batch.audio, offset)
            let features =
                try variant.bank
                ? bank.features(samples, at: offset) : Self.features(samples, models)
            guard !masks.isEmpty else { continue }
            let voices =
                try variant.shared
                ? embed(features, masks.map(\.mask), models)
                : masks.flatMap { try embed(features, [$0.mask], models) }
            for (mask, voice) in zip(masks, voices) {
                found.append((chunk, mask.speaker, mask.mask, voice))
            }
        }
        let rho = try await PLDATransform(pldaRhoModel: models.pldaRhoModel, psi: models.pldaPsi)
            .transform(found.map(\.voice))
        let offsets = batch.windows.map { Double($0) / 16_000 }
        let embeddings = zip(found, rho).map { item, rho in
            let first = item.mask.firstIndex { $0 > 1e-3 } ?? 0
            let last = item.mask.lastIndex { $0 > 1e-3 } ?? first
            return TimedEmbedding(
                chunkIndex: item.chunk, speakerIndex: item.speaker, startFrame: first,
                endFrame: last, frameWeights: item.mask,
                startTime: offsets[item.chunk] + Double(first) * frame,
                endTime: offsets[item.chunk] + Double(last + 1) * frame,
                embedding256: item.voice, rho128: rho)
        }
        let segmentation = SegmentationOutput(
            logProbs: [], speakerWeights: batch.windows.map { weights[$0] ?? nobody },
            numChunks: batch.windows.count, numFrames: frames, numSpeakers: 3,
            chunkOffsets: offsets, frameDuration: frame)
        return WindowAnalysis(segmentation, embeddings)
    }

    static func shipped(
        _ batch: Batch, _ models: OfflineDiarizerModels, warmup: Bool = false
    ) async throws -> WindowAnalysis {
        try await SpeakerPass.analyze(
            batch.audio, windows: batch.windows, models: models, config: config, warmup: warmup)
    }

    struct Heard {
        var findings = Findings()
        var live = LiveVoices()
        var spent = Spent()
        var batches: [Double] = []
    }

    static func hear(
        _ played: Played, _ analyze: (Batch) async throws -> WindowAnalysis
    ) async throws -> Heard {
        var heard = Heard()
        for batch in played.batches {
            var spent = heard.spent
            let analysis = try await measure(&spent) { try await analyze(batch) }
            heard.batches.append(spent.wall - heard.spent.wall)
            heard.spent = spent
            heard.findings.keep(analysis)
            heard.live.take(analysis)
        }
        return heard
    }

    static func sort(
        _ findings: Findings, _ models: OfflineDiarizerModels, until end: Double
    ) throws -> SpeakerSorting? {
        guard !findings.embeddings.isEmpty else { return nil }
        let manager = OfflineDiarizerManager(config: config)
        manager.initialize(models: models)
        return SpeakerSorting(try manager.cluster(findings.prepared), until: end)
    }

    static func compare(
        _ one: Heard, _ other: Heard, _ call: Bench.Call, _ models: OfflineDiarizerModels,
        until end: Double
    ) throws -> String {
        let first = one.findings.embeddings
        let second = other.findings.embeddings
        let slots =
            first.map { [$0.chunkIndex, $0.speakerIndex] }
            == second.map { [$0.chunkIndex, $0.speakerIndex] }
        var off: Float = 0
        var far = 0.0
        var same = 0
        if slots {
            for (a, b) in zip(first, second) {
                same += a.embedding256 == b.embedding256 ? 1 : 0
                let apart = vDSP.subtract(a.embedding256, b.embedding256)
                off = max(off, vDSP.maximumMagnitude(apart))
                far = max(far, VoiceprintMatch.distance(a.embedding256, b.embedding256) ?? 1)
            }
        }
        let sorted = try sort(one.findings, models, until: end)
        let again = try sort(other.findings, models, until: end)
        let labels = call.lines.map { sorted?.speaker(from: $0.start, to: $0.end) }
        let labelsAgain = call.lines.map { again?.speaker(from: $0.start, to: $0.end) }
        let live = call.lines.map { one.live.voice(from: $0.start, to: $0.end) }
        let liveAgain = call.lines.map { other.live.voice(from: $0.start, to: $0.end) }
        return "masks same \(one.findings.masks == other.findings.masks), "
            + "voices' slots same \(slots), \(same) of \(first.count) embeddings the same bits, "
            + "largest difference \(off), farthest cosine distance \(far), "
            + "speakers \(sorted?.speakers ?? 0) and \(again?.speakers ?? 0), "
            + "spans same \(sorted?.spans == again?.spans), "
            + "line speakers same \(labels == labelsAgain), live labels same \(live == liveAgain)"
    }

    static func hourly(_ spent: Spent, _ seconds: Double) -> String {
        String(
            format: "%.1f s CPU, %.1f s wall, %.0f G instructions per hour of call",
            spent.cpu * 3600 / seconds, spent.wall * 3600 / seconds,
            spent.instructions / 1e9 * 3600 / seconds)
    }

    static func ms(_ seconds: Double) -> String { String(format: "%.3f ms", seconds * 1000) }

    static func spread(_ times: [Double]) -> String {
        let sorted = times.sorted()
        return "median \(ms(sorted[sorted.count / 2])) worst \(ms(sorted.last ?? 0)) "
            + "of \(times.count)"
    }

    static func calls() async throws -> [Bench.Call] {
        let synth = try Fixture.synth()
        let turns = try Fixture.synthTurns().sorted { $0.start < $1.start }
        let end = Double(synth.count) / 16_000
        let script = turns.map {
            Bench.Line(
                start: $0.start, end: min($0.end, end), said: [$0.speaker: $0.end - $0.start])
        }
        var calls = [Bench.Call(name: "fixture, 4 voices", audio: synth, lines: script)]
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "speaker-pass-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let six = [
            "Ana": "Samantha", "Bo": "Daniel", "Cy": "Karen", "Dee": "Rishi", "Eli": "Kathy",
            "Fay": "Moira",
        ]
        let two = six.filter { ["Ana", "Bo"].contains($0.key) }
        let four = six.filter { !["Eli", "Fay"].contains($0.key) }
        let talk = try await Bench.make(
            Bench.Scene(name: "talk", seconds: 60, voices: two, seed: 2), in: folder)
        calls.append(try quiet(#require(talk)))
        let busy = try await Bench.make(
            Bench.Scene(name: "busy, 4 voices", seconds: 180, voices: four, seed: 4), in: folder)
        calls.append(try #require(busy))
        let many = try await Bench.make(
            Bench.Scene(
                name: "many, 6 voices, short turns", seconds: 180, voices: six,
                turns: six.mapValues { _ in [1] }, seed: 6), in: folder)
        calls.append(try #require(many))
        return calls
    }

    static func quiet(_ talk: Bench.Call) -> Bench.Call {
        let gaps = [3.0, 9, 16, 5, 24, 12, 45]
        var audio: [Float] = []
        var lines: [Bench.Line] = []
        for (index, line) in talk.lines.enumerated() {
            audio += [Float](repeating: 0, count: Int(gaps[index % gaps.count] * 16_000))
            let start = Double(audio.count) / 16_000
            audio += talk.audio[Int(line.start * 16_000)..<Int(line.end * 16_000)]
            lines.append(
                Bench.Line(start: start, end: Double(audio.count) / 16_000, said: line.said))
        }
        return Bench.Call(name: "quiet, 2 voices", audio: audio, lines: lines)
    }

    @Test func aWholeCallByStep() async throws {
        let folder = try #require(Fixture.models)
        let models = try await SpeakerModels.load(from: folder)
        let bank = try FastBank(models: folder)
        for (index, call) in try await Self.calls().enumerated() {
            let played = Self.play(call)
            let windows = played.windows
            var silent = 0
            for (audio, offset) in windows where Self.isSilent(try Self.samples(audio, offset)) {
                silent += 1
            }
            if index == 0 {
                _ = try await Self.shipped(played.batches[0], models, warmup: true)
            }
            let shipped = try await Self.hear(played) { try await Self.shipped($0, models) }
            let voices = Dictionary(grouping: shipped.findings.embeddings, by: \.chunkIndex)
            let counts = (1...3).map { size in voices.values.count { $0.count == size } }
            Self.show(
                "\(call.name), \(Int(played.end)) s: \(windows.count) windows run in "
                    + "\(played.batches.count) batches, \(played.skipped) skipped, \(silent) run "
                    + "all zeros, \(windows.count - voices.count) with no voice to embed, "
                    + "1, 2, 3 voices in \(counts)")
            Self.show(
                "\(call.name) shipped: \(Self.hourly(shipped.spent, played.end)), "
                    + "CPU a window \(Self.ms(shipped.spent.cpu / Double(windows.count))), "
                    + "a batch \(Self.spread(shipped.batches))")
            try await split(call.name, played, models, bank)
            for variant in Self.variants {
                bank.forget()
                let heard = try await Self.hear(played) {
                    try await Self.analyze($0, variant, models, bank)
                }
                Self.show("\(call.name) \(variant.name): \(Self.hourly(heard.spent, played.end))")
                let same = try Self.compare(shipped, heard, call, models, until: played.end)
                Self.show("\(call.name) \(variant.name): \(same)")
            }
        }
    }

    private func split(
        _ name: String, _ played: Played, _ models: OfflineDiarizerModels, _ bank: FastBank
    ) async throws {
        var spent: [String: Spent] = [:]
        var embeddings = 0
        var featureOff: Float = 0
        var halves = 0
        var live = LiveVoices()
        var findings = Findings()
        func step<T>(_ name: String, _ work: () async throws -> T) async rethrows -> T {
            var now = spent[name] ?? Spent()
            let value = try await Self.measure(&now, work)
            spent[name] = now
            return value
        }
        bank.forget()
        let plda = PLDATransform(pldaRhoModel: models.pldaRhoModel, psi: models.pldaPsi)
        for batch in played.batches {
            let segmentation = try await step("1 segmentation step") {
                try await OfflineSegmentationProcessor().process(
                    audioSource: batch.audio, segmentationModel: models.segmentationModel,
                    config: Self.config, windowOffsets: batch.windows, warmup: false)
            }
            let audio = try batch.windows.map { try Self.samples(batch.audio, $0) }
            let input = try Self.array(audio, shape: [audio.count, 1, Self.window])
            _ = try await step("1a segmentation model alone") {
                try models.segmentationModel.predictionNow(
                    from: ZeroCopyDiarizerFeatureProvider(
                        features: ["audio": MLFeatureValue(multiArray: input)]),
                    options: MLPredictionOptions())
            }
            let extractor = OfflineEmbeddingExtractor(
                fbankModel: models.fbankModel, embeddingModel: models.embeddingModel,
                pldaTransform: plda, config: Self.config)
            let found = try await step("2 embedding step") {
                try await extractor.extractEmbeddings(
                    audioSource: batch.audio, segmentation: segmentation, warmup: false)
            }
            embeddings += found.count
            for (window, samples) in audio.enumerated() {
                let features = try await step("2a filter bank model and recenter") {
                    try Self.features(samples, models)
                }
                let quick = await step("2b fast bank, new frames only") {
                    bank.features(samples, at: batch.windows[window])
                }
                let difference = FastBank.difference(features, quick)
                featureOff = max(featureOff, difference.most)
                halves += difference.halves
                let masks = Self.masks(segmentation.speakerWeights[window]).map(\.mask)
                guard !masks.isEmpty else { continue }
                _ = try await step("2d embedding model, a run a voice") {
                    try masks.flatMap { try Self.embed(features, [$0], models) }
                }
                _ = try await step("2e embedding model, a run a window") {
                    try Self.embed(features, masks, models)
                }
            }
            if !found.isEmpty {
                _ = try await step("2f PLDA step") {
                    try await plda.transform(found.map(\.embedding256))
                }
            }
            await step("3 keep and live sort") {
                let analysis = WindowAnalysis(segmentation, found)
                findings.keep(analysis)
                live.take(analysis)
            }
        }
        for (audio, offset) in played.windows {
            let samples = try Self.samples(audio, offset)
            bank.forget()
            _ = await step("2c fast bank, every frame") { bank.features(samples, at: offset) }
        }
        let windows = Double(played.windows.count)
        for (step, spent) in spent.sorted(by: { $0.key < $1.key }) {
            Self.show(
                "\(name) step \(step): \(Self.hourly(spent, played.end)), "
                    + "\(Self.ms(spent.cpu / windows)) CPU and \(Self.ms(spent.wall / windows)) "
                    + "wall a window")
        }
        Self.show(
            "\(name) fast bank against the model: largest difference \(featureOff), "
                + "\(halves) of \(played.windows.count * 80 * 998) values differ as Float16; "
                + "\(embeddings) embeddings")
        var fed = Spent()
        await Self.measure(&fed) { Self.feedAnHour() }
        Self.show("\(name) step 0 the feed alone: \(Self.hourly(fed, 3600))")
    }

    static func feedAnHour() {
        var feed = WindowFeed(window: window, step: 32_000)
        for second in 0..<3600 {
            let piece = [Float](repeating: 0.1, count: 16_000)
            for slice in feed.slices(of: piece, at: second * 16_000) { feed.append(slice) }
            feed.advance(past: feed.ready(final: false))
        }
    }

    @Test func aBusyMachine() async throws {
        let folder = try #require(Fixture.models)
        try await Task(priority: .userInitiated) { try await Self.crowd(folder) }.value
    }

    static func crowd(_ folder: URL) async throws {
        let models = try await SpeakerModels.load(from: folder)
        let bank = try FastBank(models: folder)
        let audio = FeedAudio(start: 0, samples: try Fixture.synth())
        let offsets = Array(stride(from: 0, to: 320_000, by: 32_000))
        let cores = ProcessInfo.processInfo.activeProcessorCount
        for busy in [0, cores, cores * 2, cores * 4] {
            let threads = (0..<busy).map { _ in Spinner() }
            for thread in threads { thread.start() }
            defer { for thread in threads { thread.stop() } }
            for isShipped in [true, false] {
                bank.forget()
                var times: [Double] = []
                for offset in offsets + offsets {
                    let batch = Batch(audio: audio, windows: [offset])
                    var spent = Spent()
                    _ = try await measure(&spent) {
                        try await isShipped
                            ? shipped(batch, models)
                            : analyze(batch, everything, models, bank)
                    }
                    times.append(spent.wall)
                }
                let median = times.sorted()[times.count / 2]
                show(
                    "\(cores) cores, \(busy) busy threads, \(isShipped ? "shipped" : "all four"): "
                        + "a window \(spread(times)), "
                        + String(format: "%.1f times real time", 2 / median))
            }
        }
    }

    @Test func batchesAndUnits() async throws {
        let folder = try #require(Fixture.models)
        let models = try await SpeakerModels.load(from: folder)
        let audio = FeedAudio(start: 0, samples: try Fixture.synth())
        func segment(_ model: MLModel, _ offsets: [Int]) async throws {
            _ = try await OfflineSegmentationProcessor().process(
                audioSource: audio, segmentationModel: model, config: Self.config,
                windowOffsets: offsets, warmup: false)
        }
        for size in [1, 2, 5, 10] {
            let offsets = Array(stride(from: 0, to: size * 32_000, by: 32_000))
            try await segment(models.segmentationModel, offsets)
            var spent = Spent()
            for _ in 0..<3 {
                try await Self.measure(&spent) {
                    try await segment(models.segmentationModel, offsets)
                }
            }
            Self.show(
                "segmentation in batches of \(size): \(Self.ms(spent.cpu / Double(3 * size))) CPU, "
                    + "\(Self.ms(spent.wall / Double(3 * size))) wall a window")
        }
        let plda = PLDATransform(pldaRhoModel: models.pldaRhoModel, psi: models.pldaPsi)
        for size in [1, 5] {
            var spent = Spent()
            let voices = [[Float]](repeating: [Float](repeating: 0.06, count: 256), count: size)
            for _ in 0..<50 {
                _ = try await Self.measure(&spent) { try await plda.transform(voices) }
            }
            Self.show("PLDA of \(size): \(Self.ms(spent.cpu / 50)) CPU a call")
        }
        let samples = try Self.samples(audio, 0)
        let mask = [Float](repeating: 1, count: Self.frames)
        let units: [(String, MLComputeUnits)] = [
            ("CPU only", .cpuOnly), ("CPU and Neural Engine", .cpuAndNeuralEngine),
            ("CPU and GPU", .cpuAndGPU),
        ]
        for (name, unit) in units {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = unit
            func load(_ file: String) throws -> MLModel {
                try MLModel(
                    contentsOf: folder.appending(path: file + ".mlmodelc"),
                    configuration: configuration)
            }
            let set = OfflineDiarizerModels(
                segmentationModel: try load("Segmentation"), fbankModel: try load("FBank"),
                embeddingModel: try load("Embedding"), pldaRhoModel: models.pldaRhoModel,
                pldaPsi: models.pldaPsi, compilationDuration: 0)
            let features = try Self.features(samples, set)
            _ = try Self.embed(features, [mask], set)
            try await segment(set.segmentationModel, [0])
            var bank = Spent()
            var embedding = Spent()
            var segmentation = Spent()
            for _ in 0..<5 {
                _ = try await Self.measure(&bank) { try Self.features(samples, set) }
                _ = try await Self.measure(&embedding) { try Self.embed(features, [mask], set) }
                try await Self.measure(&segmentation) {
                    try await segment(set.segmentationModel, [0])
                }
            }
            let steps = [
                ("filter bank", bank), ("embedding", embedding), ("segmentation", segmentation),
            ]
            for (step, spent) in steps {
                Self.show(
                    "\(name), \(step): \(Self.ms(spent.cpu / 5)) CPU, "
                        + "\(Self.ms(spent.wall / 5)) wall a window")
            }
        }
    }
}

final class Spinner: Sendable {
    private let stopped = Atomic<Bool>(false)

    func start() {
        let thread = Thread { [self] in
            var value = 1.0
            while !stopped.load(ordering: .relaxed) {
                for _ in 0..<10_000 { value = (value * 1.000_1).truncatingRemainder(dividingBy: 7) }
            }
            if value == 0 { print("") }
        }
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func stop() { stopped.store(true, ordering: .relaxed) }
}

final class FastBank {
    static let count = 998
    static let bands = 80

    private let hann: [Float]
    private let mel: [(first: Int, weights: [Float])]
    private let setup: FFTSetup
    private let rows = UnsafeMutablePointer<Float>.allocate(capacity: 998 * 80)
    private let frame = UnsafeMutablePointer<Float>.allocate(capacity: 512)
    private let shaped = UnsafeMutablePointer<Float>.allocate(capacity: 512)
    private let real = UnsafeMutablePointer<Float>.allocate(capacity: 256)
    private let imaginary = UnsafeMutablePointer<Float>.allocate(capacity: 256)
    private let power = UnsafeMutablePointer<Float>.allocate(capacity: 257)
    private var last: Int?

    init(models: URL) throws {
        let blob = try Data(contentsOf: models.appending(path: "FBank.mlmodelc/weights/weight.bin"))
        func floats(_ record: Int) -> [Float] {
            blob.withUnsafeBytes { bytes in
                let size = Int(bytes.loadUnaligned(fromByteOffset: record + 8, as: UInt64.self))
                let start = Int(bytes.loadUnaligned(fromByteOffset: record + 16, as: UInt64.self))
                return (0..<(size / 4)).map {
                    bytes.loadUnaligned(fromByteOffset: start + $0 * 4, as: Float.self)
                }
            }
        }
        hann = floats(1_135_168)
        let dense = floats(64)
        mel = (0..<Self.bands).map { band in
            let row = Array(dense[(band * 257)..<((band + 1) * 257)])
            let first = row.firstIndex { $0 != 0 } ?? 0
            let last = row.lastIndex { $0 != 0 } ?? 0
            return (first, Array(row[first...last]))
        }
        setup = try #require(vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)))
        shaped.initialize(repeating: 0, count: 512)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        for buffer in [rows, frame, shaped, real, imaginary, power] { buffer.deallocate() }
    }

    func forget() { last = nil }

    func features(_ samples: [Float], at offset: Int) -> MLMultiArray {
        var kept = 0
        if let last, offset >= last, (offset - last) % 160 == 0, (offset - last) / 160 < Self.count
        {
            let moved = (offset - last) / 160
            kept = Self.count - moved
            memmove(
                rows, rows + moved * Self.bands, kept * Self.bands * MemoryLayout<Float>.stride)
        }
        last = offset
        samples.withUnsafeBufferPointer { samples in
            for index in kept..<Self.count { fill(index, from: samples.baseAddress! + index * 160) }
        }
        guard
            let array = try? ANEMemoryUtils.createAlignedArray(
                shape: [1, 1, 80, 998], dataType: .float32)
        else { preconditionFailure("no memory for a window's features") }
        let out = array.dataPointer.assumingMemoryBound(to: Float.self)
        let stride = array.strides[2].intValue
        for band in 0..<Self.bands {
            var mean: Float = 0
            vDSP_meanv(rows + band, Self.bands, &mean, vDSP_Length(Self.count))
            var minus = -mean
            vDSP_vsadd(
                rows + band, Self.bands, &minus, out + band * stride, 1, vDSP_Length(Self.count))
        }
        SpeakerPassBenchmark.recenter(array, samples)
        return array
    }

    private func fill(_ index: Int, from samples: UnsafePointer<Float>) {
        var scale: Float = 32_768
        vDSP_vsmul(samples, 1, &scale, frame, 1, 400)
        var mean: Float = 0
        vDSP_meanv(frame, 1, &mean, 400)
        var minus = -mean
        vDSP_vsadd(frame, 1, &minus, frame, 1, 400)
        shaped[0] = frame[0] - 0.97 * frame[0]
        for place in 1..<400 { shaped[place] = frame[place] - 0.97 * frame[place - 1] }
        vDSP_vmul(shaped, 1, hann, 1, shaped, 1, 400)
        var split = DSPSplitComplex(realp: real, imagp: imaginary)
        shaped.withMemoryRebound(to: DSPComplex.self, capacity: 256) {
            vDSP_ctoz($0, 2, &split, 1, 256)
        }
        vDSP_fft_zrip(setup, &split, 1, 9, FFTDirection(kFFTDirection_Forward))
        power[256] = imaginary[0] * imaginary[0] / 4
        power[0] = real[0] * real[0] / 4
        for bin in 1..<256 {
            power[bin] = (real[bin] * real[bin] + imaginary[bin] * imaginary[bin]) / 4
        }
        let out = rows + index * Self.bands
        for (band, filter) in mel.enumerated() {
            var sum: Float = 0
            vDSP_dotpr(
                power + filter.first, 1, filter.weights, 1, &sum, vDSP_Length(filter.weights.count))
            out[band] = max(sum + 1e-6, 1e-6)
        }
        var count = Int32(Self.bands)
        vvlogf(out, out, &count)
    }

    static func difference(
        _ one: MLMultiArray, _ other: MLMultiArray
    ) -> (most: Float, halves: Int) {
        let a = one.dataPointer.assumingMemoryBound(to: Float.self)
        let b = other.dataPointer.assumingMemoryBound(to: Float.self)
        let steps = [one, other].map { ($0.strides[2].intValue, $0.strides[3].intValue) }
        var most: Float = 0
        var halves = 0
        for band in 0..<bands {
            for frame in 0..<count {
                let x = a[band * steps[0].0 + frame * steps[0].1]
                let y = b[band * steps[1].0 + frame * steps[1].1]
                most = max(most, abs(x - y))
                if Float16(x) != Float16(y) { halves += 1 }
            }
        }
        return (most, halves)
    }
}
