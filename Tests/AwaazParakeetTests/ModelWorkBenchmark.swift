import AVFAudio
import Accelerate
import AwaazAudio
import AwaazCore
import AwaazSpeech
@preconcurrency import CoreML
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

private func ms(_ duration: Duration) -> Double { duration / .milliseconds(1) }

private func fixed(_ value: Double, _ digits: Int = 2) -> String {
    String(format: "%.\(digits)f", value)
}

private func spread(_ times: [Double]) -> String {
    let sorted = times.sorted()
    guard let last = sorted.last else { return "none" }
    let high = sorted[max(0, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)]
    let middle = sorted[sorted.count / 2]
    return
        "median \(fixed(middle, 1)) ms, p95 \(fixed(high, 1)) ms, worst \(fixed(last, 1)) ms, n \(sorted.count)"
}

private func footprint() -> Double {
    var info = rusage_info_v4()
    let failed = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return failed == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : -1
}

private final class GraphRunner {
    let graph: bnns_graph_t
    let context: bnns_graph_context_t
    let workspace: UnsafeMutableRawPointer?
    let workspaceBytes: Int
    let places: [String: Int]
    var arguments: [bnns_graph_argument_t]

    init(_ url: URL, oneThread: Bool) throws {
        let options = BNNSGraphCompileOptionsMakeDefault()
        defer { BNNSGraphCompileOptionsDestroy(options) }
        BNNSGraphCompileOptionsSetTargetSingleThread(options, oneThread)
        let graph = BNNSGraphCompileFromFile(url.path(percentEncoded: false), nil, options)
        self.graph = graph
        guard graph.data != nil else { throw CocoaError(.fileReadCorruptFile) }
        let context = BNNSGraphContextMake(graph)
        self.context = context
        guard context.data != nil else { throw CocoaError(.fileReadCorruptFile) }
        let size = BNNSGraphContextGetWorkspaceSize(context, nil)
        let page = Int(getpagesize())
        let workspaceBytes = size > 1 << 40 ? 0 : (size + page - 1) / page * page
        self.workspaceBytes = workspaceBytes
        workspace =
            workspaceBytes > 0
            ? UnsafeMutableRawPointer.allocate(byteCount: workspaceBytes, alignment: page) : nil
        let count = BNNSGraphGetArgumentCount(graph, nil)
        var names = [UnsafePointer<CChar>?](repeating: nil, count: count)
        _ = names.withUnsafeMutableBufferPointer {
            BNNSGraphGetArgumentNames(graph, nil, count, $0.baseAddress!)
        }
        var places: [String: Int] = [:]
        for name in names.compactMap({ $0 }) {
            places[String(cString: name)] = BNNSGraphGetArgumentPosition(graph, nil, name)
        }
        self.places = places
        arguments = [bnns_graph_argument_t](repeating: bnns_graph_argument_t(), count: count)
    }

    deinit {
        BNNSGraphContextDestroy(context)
        workspace?.deallocate()
        free(graph.data)
    }

    func bind<Element>(_ name: String, _ buffer: UnsafeMutableBufferPointer<Element>) {
        guard let place = places[name] else {
            print("BENCH graph has no argument \(name): \(places)")
            return
        }
        arguments[place].data_ptr = UnsafeMutableRawPointer(buffer.baseAddress!)
        arguments[place].data_ptr_size = buffer.count * MemoryLayout<Element>.stride
    }

    func run() throws {
        let count = arguments.count
        let failed = arguments.withUnsafeMutableBufferPointer {
            BNNSGraphContextExecute(
                context, nil, count, $0.baseAddress!, workspaceBytes,
                workspace?.assumingMemoryBound(to: CChar.self))
        }
        guard failed == 0 else { throw CocoaError(.executableLoad) }
    }
}

private func floats(_ count: Int) -> UnsafeMutableBufferPointer<Float> {
    let buffer = UnsafeMutableBufferPointer<Float>.allocate(capacity: count)
    buffer.initialize(repeating: 0)
    return buffer
}

private protocol Greedy: AnyObject {
    func reset()
    func decode(
        _ encoded: MLMultiArray, _ range: Range<Int>
    ) throws
        -> [UnifiedRnntDecoder.Emission]
}

private final class PresentLoop: Greedy {
    let decoder: UnifiedRnntDecoder
    init(_ decoder: UnifiedRnntDecoder) { self.decoder = decoder }
    func reset() { try! decoder.reset() }
    func decode(
        _ encoded: MLMultiArray, _ range: Range<Int>
    ) throws
        -> [UnifiedRnntDecoder.Emission]
    { try decoder.decode(encoded: encoded, frameRange: range) }
}
private final class GraphLoop: Greedy {
    let predictor: GraphRunner
    let joint: GraphRunner
    let token = UnsafeMutableBufferPointer<Int32>.allocate(capacity: 1)
    let one = UnsafeMutableBufferPointer<Int32>.allocate(capacity: 1)
    let id = UnsafeMutableBufferPointer<Int32>.allocate(capacity: 1)
    let topIDs = UnsafeMutableBufferPointer<Int32>.allocate(capacity: 64)
    let prob = floats(1)
    let topLogits = floats(64)
    let output = floats(640)
    let step = floats(1024)
    var before = (h: floats(1280), c: floats(1280))
    var after = (h: floats(1280), c: floats(1280))
    var last = Int32(1024)

    init(_ directory: URL, predictorOneThread: Bool, jointOneThread: Bool) throws {
        let names = ModelNames.ParakeetUnified.self
        predictor = try GraphRunner(
            directory.appending(path: names.decoderFile), oneThread: predictorOneThread)
        joint = try GraphRunner(
            directory.appending(path: names.jointDecisionFile), oneThread: jointOneThread)
        one[0] = 1
        predictor.bind("targets", token)
        predictor.bind("target_length", one)
        predictor.bind("decoder", output)
        joint.bind("decoder_step", output)
        joint.bind("encoder_step", step)
        joint.bind("token_id", id)
        joint.bind("token_prob", prob)
        joint.bind("top_k_ids", topIDs)
        joint.bind("top_k_logits", topLogits)
    }

    func reset() {
        for buffer in [before.h, before.c] { buffer.update(repeating: 0) }
        last = 1024
    }

    func predict() throws {
        token[0] = last
        predictor.bind("h_in", before.h)
        predictor.bind("c_in", before.c)
        predictor.bind("h_out", after.h)
        predictor.bind("c_out", after.c)
        try predictor.run()
    }

    func decode(
        _ encoded: MLMultiArray, _ range: Range<Int>
    ) throws
        -> [UnifiedRnntDecoder.Emission]
    {
        var emissions: [UnifiedRnntDecoder.Emission] = []
        try predict()
        let source = encoded.dataPointer.assumingMemoryBound(to: Float.self)
        let across = encoded.strides[1].intValue
        let along = encoded.strides[2].intValue
        for frame in range {
            cblas_scopy(
                1024, source + frame * along, Int32(across), step.baseAddress!, 1)
            for _ in 0..<10 {
                try joint.run()
                guard id[0] != 1024 else { break }
                emissions.append(
                    UnifiedRnntDecoder.Emission(
                        token: Int(id[0]), frame: frame, prob: prob[0],
                        alternatives: UnifiedRnntDecoder.alternatives(
                            ids: (0..<8).map { Int(topIDs[$0]) },
                            logits: (0..<8).map { topLogits[$0] }, emitted: Int(id[0]),
                            prob: prob[0], blank: 1024)))
                last = id[0]
                swap(&before, &after)
                try predict()
            }
        }
        return emissions
    }
}

private func pairLoop(_ directory: URL) throws -> GraphLoop {
    try GraphLoop(directory, predictorOneThread: false, jointOneThread: true)
}

private final class PairDecoder: WindowDecoding {
    let loop: GraphLoop

    init(_ directory: URL) throws { loop = try pairLoop(directory) }

    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        try loop.decode(encoded, frameRange).map {
            UnifiedRnntDecoder.Emission(
                token: $0.token, frame: $0.frame + globalFrameOffset, prob: $0.prob,
                alternatives: $0.alternatives)
        }
    }

    private func array(_ from: UnsafeMutableBufferPointer<Float>) -> MLMultiArray {
        let array = try! MLMultiArray(shape: [2, 1, 640], dataType: .float32)
        array.dataPointer.assumingMemoryBound(to: Float.self).update(
            from: from.baseAddress!, count: 1280)
        return array
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        UnifiedRnntDecoder.Snapshot(
            token: loop.last, h: array(loop.before.h), c: array(loop.before.c))
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) {
        loop.last = snapshot.token
        for index in 0..<1280 {
            loop.before.h[index] = snapshot.h[index].floatValue
            loop.before.c[index] = snapshot.c[index].floatValue
        }
    }

    func reset() throws { loop.reset() }
}

private final class Heard: Sendable {
    struct Sum {
        var windows: [Int] = []
        var seconds: [Double] = []
        var live = 0
        var differing: [String] = []
    }
    private let held = Mutex(Sum())
    var sum: Sum { held.withLock { $0 } }
    func add(_ change: (inout Sum) -> Void) { held.withLock { change(&$0) } }
    func clear() { held.withLock { $0 = Sum() } }
}

private final class BothLive: WindowDecoding {
    let main: any WindowDecoding
    let other: any WindowDecoding
    let heard: Heard

    init(_ main: any WindowDecoding, _ other: any WindowDecoding, _ heard: Heard) {
        self.main = main
        self.other = other
        self.heard = heard
    }

    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        other.restore(main.snapshot())
        let said = try main.decode(
            encoded: encoded, frameRange: frameRange, globalFrameOffset: globalFrameOffset)
        let also = try other.decode(
            encoded: encoded, frameRange: frameRange, globalFrameOffset: globalFrameOffset)
        let difference = Identity.difference(said, also)
        heard.add {
            $0.live += 1
            if let difference { $0.differing.append("live: \(difference)") }
        }
        return said
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot { main.snapshot() }
    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) { main.restore(snapshot) }
    func reset() throws { try main.reset() }
}

private actor SplitWhole: WholeTakeHearing {
    let encoder: MLModel
    let extractor = UnifiedMelExtractor(windowSamples: 240_000)
    let loop: any Greedy
    let other: (any Greedy)?
    let heard: Heard?
    let tokenizer: Tokenizer
    private var encodeMs = 0.0
    private var decodeMs = 0.0

    init(_ directory: URL, pair: Bool, heard: Heard? = nil) async throws {
        encoder = try await ModelWorkBenchmark.whole(directory)
        self.heard = heard
        if pair {
            loop = try pairLoop(directory)
        } else {
            loop = PresentLoop(try await ModelWorkBenchmark.present(directory))
        }
        if heard == nil {
            other = nil
        } else if pair {
            other = PresentLoop(try await ModelWorkBenchmark.present(directory))
        } else {
            other = try pairLoop(directory)
        }
        tokenizer = try Tokenizer(
            vocabPath: directory.appending(path: ModelNames.ParakeetUnified.vocab))
    }

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        let began = ModelWorkBenchmark.clock.now
        let padded = samples + [Float](repeating: 0, count: 240_000 - samples.count)
        let (mel, length) = try extractor.features(window: padded, validCount: samples.count)
        let output = try await encoder.prediction(
            from: UnifiedEncoderFeatureProvider(mel: mel, melLength: length))
        let encoded = try #require(output.featureValue(for: "encoder")?.multiArrayValue)
        let frames = try #require(output.featureValue(for: "encoder_length")?.multiArrayValue)[0]
        let encodedAt = ModelWorkBenchmark.clock.now
        loop.reset()
        let emissions = try loop.decode(
            encoded, 0..<min(frames.intValue, encoded.shape[2].intValue))
        encodeMs = ms(encodedAt - began)
        decodeMs = ms(ModelWorkBenchmark.clock.now - encodedAt)
        if let other, let heard {
            other.reset()
            let also = try other.decode(
                encoded, 0..<min(frames.intValue, encoded.shape[2].intValue))
            let difference = Identity.difference(emissions, also)
            heard.add {
                $0.windows.append(samples.hashValue)
                $0.seconds.append(Double(samples.count) / 16_000)
                if let difference { $0.differing.append("whole: \(difference)") }
            }
        }
        var windows: [ChunkProcessor.TokenWindow] = emissions.map {
            (
                token: $0.token, timestamp: $0.frame, confidence: $0.prob, duration: 0,
                alternatives: $0.alternatives
            )
        }
        windows = ChunkProcessor().collapseSeamWordDuplicates(
            windows, vocabulary: tokenizer.vocabulary)
        let timings = WholeUnifiedEngine.tokenTimings(
            from: windows, secondsPerFrame: 0.08, vocabulary: tokenizer.vocabulary,
            clipDuration: Double(samples.count) / 16_000)
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: tokenizer.decode(ids: windows.map(\.token)), tokenTimings: timings)
    }

    func last() -> (encode: Double, decode: Double) { (encodeMs, decodeMs) }
}

private final class Burners: Sendable {
    private let stopped = Atomic(false)

    init(_ count: Int) {
        for _ in 0..<count {
            let thread = Thread { [self] in
                var value = 1.0001
                while !stopped.load(ordering: .relaxed) {
                    for _ in 0..<10_000 { value = (value * 1.0001).squareRoot() + 0.5 }
                }
                if value == 0 { print("") }
            }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    func stop() { stopped.store(true, ordering: .relaxed) }
}

private struct Piece {
    var samples: [Float]
    var label: String
    var kind: String
    var carries = false
    var stepped = false
}

private struct Dice {
    var state: UInt64

    mutating func next() -> Float {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(state >> 40) / Float(1 << 24)
    }

    mutating func pick(_ count: Int) -> Int { min(count - 1, Int(next() * Float(count))) }
}

private enum Identity {
    static func hear(
        _ loop: any Greedy, _ encoded: MLMultiArray, _ frames: Int, _ piece: Piece
    ) throws -> [UnifiedRnntDecoder.Emission] {
        if !piece.carries { loop.reset() }
        guard piece.stepped else { return try loop.decode(encoded, 0..<frames) }
        var heard: [UnifiedRnntDecoder.Emission] = []
        for start in stride(from: 0, to: frames, by: 7) {
            heard += try loop.decode(encoded, start..<min(start + 7, frames))
        }
        return heard
    }

    static func difference(
        _ now: [UnifiedRnntDecoder.Emission], _ other: [UnifiedRnntDecoder.Emission]
    ) -> String? {
        for (index, (a, b)) in zip(now, other).enumerated() {
            if a.token != b.token { return "token \(index): \(a.token) \(b.token)" }
            if a.frame != b.frame { return "frame of token \(index): \(a.frame) \(b.frame)" }
            if a.prob.bitPattern != b.prob.bitPattern {
                return "probability of token \(index): \(a.prob) \(b.prob)"
            }
            if a.alternatives.map(\.token) != b.alternatives.map(\.token) {
                return "runners-up of token \(index)"
            }
            if a.alternatives.map(\.prob.bitPattern) != b.alternatives.map(\.prob.bitPattern) {
                return "runners-up probability of token \(index)"
            }
        }
        return now.count == other.count ? nil : "count: \(now.count) \(other.count)"
    }

    static func pieces(of speech: [Float], _ name: String, count: Int, seed: UInt64) -> [Piece] {
        var dice = Dice(state: seed)
        let lengths = [0.6, 1.5, 3, 6, 10, 14.9]
        let noises: [Float] = [0, 0.003, 0.01, 0.03, 0.1]
        let gains: [(name: String, by: Float)] = [
            ("normal", 1), ("quiet", 0.01), ("soft", 0.1), ("clipped", 12),
        ]
        var pieces: [Piece] = []
        for index in 0..<count {
            let seconds = lengths[index % lengths.count]
            let length = Int(seconds * 16_000)
            let start = dice.pick(max(1, speech.count - length))
            let noise = noises[dice.pick(noises.count)]
            let gain = gains[(index / lengths.count + index) % gains.count]
            var samples = Array(speech[start..<min(speech.count, start + length)])
            for at in samples.indices {
                let hiss = noise * (dice.next() * 2 - 1)
                let loud = (samples[at] + hiss) * gain.by
                samples[at] = max(-1, min(1, loud))
            }
            let label = "\(name) from \(start), \(seconds) s, noise \(noise), \(gain.name)"
            pieces.append(
                Piece(
                    samples: samples, label: label, kind: gain.name, carries: dice.pick(3) == 0,
                    stepped: dice.pick(4) == 0))
        }
        return pieces
    }

    private static func sound(_ kind: String, _ at: Int, _ dice: inout Dice) -> Float {
        let time = Float(at) / 16_000
        switch kind {
        case "noise": return dice.next() * 2 - 1
        case "tone": return sin(time * 2764)
        case "hum":
            let low: Float = sin(time * 314)
            let high: Float = sin(time * 942)
            return low + 0.3 * high
        case "clicks": return at % 5000 < 8 ? 1 : 0
        case "knocks":
            let fall: Float = exp(-Float(at % 9000) / 400)
            let ring: Float = sin(time * 1200)
            return fall * ring
        case "sweep":
            let pitch: Float = 400 + 200 * time
            return sin(time * pitch)
        case "steps": return at % 16_000 < 8000 ? 1 : -1
        default: return 0
        }
    }

    static func speechless() -> [Piece] {
        var dice = Dice(state: 77)
        let kinds = ["zeros", "noise", "tone", "hum", "clicks", "knocks", "sweep", "steps"]
        let levels: [Float] = [0.0005, 0.01, 0.2]
        var pieces: [Piece] = []
        for index in 0..<72 {
            let count = Int([1.0, 5, 14.9][index % 3] * 16_000)
            let level = levels[(index / 3) % 3]
            let kind = kinds[index / 9]
            var samples = [Float](repeating: 0, count: count)
            for at in samples.indices { samples[at] = level * sound(kind, at, &dice) }
            pieces.append(
                Piece(samples: samples, label: "no speech, \(kind) \(level)", kind: "no speech"))
        }
        return pieces
    }
}

private let benches = ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"
private let checks = ProcessInfo.processInfo.environment["AWAAZ_DECODE_CHECK"] == "1"

@Suite(.serialized, .enabled(if: benches))
struct ModelWorkBenchmark {
    static let clock = ContinuousClock()

    static func model() -> URL? {
        ProcessInfo.processInfo.environment["AWAAZ_BENCH_MODEL"].map { URL(filePath: $0) }
    }

    static func speech(_ name: String) throws -> [Float] {
        let folder = try #require(ProcessInfo.processInfo.environment["AWAAZ_BENCH_SPEECH"])
        return try samples(of: URL(filePath: folder).appending(path: name))
    }

    static func samples(of url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(
            UnsafeBufferPointer(
                start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))
    }

    static func speechFiles() throws -> [String] {
        let folder = try #require(ProcessInfo.processInfo.environment["AWAAZ_BENCH_SPEECH"])
        return try FileManager.default.contentsOfDirectory(atPath: folder)
            .filter { $0.hasSuffix(".wav") }.sorted()
    }

    static func load(
        _ directory: URL, _ file: String, _ units: MLComputeUnits, _ function: String?
    )
        async throws -> MLModel
    {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        if let function { configuration.functionName = function }
        return try await MLModel.load(
            contentsOf: directory.appending(path: file), configuration: configuration)
    }

    static func present(_ directory: URL) async throws -> UnifiedRnntDecoder {
        let names = ModelNames.ParakeetUnified.self
        return try UnifiedRnntDecoder(
            decoderModel: try await load(directory, names.decoderFile, .cpuOnly, nil),
            jointDecisionModel: try await load(directory, names.jointDecisionFile, .cpuOnly, nil),
            config: UnifiedLatency.standard.config)
    }

    static func whole(_ directory: URL) async throws -> MLModel {
        try await load(
            directory, ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8),
            .cpuAndNeuralEngine, nil)
    }

    static func encode(
        _ encoder: MLModel, _ extractor: UnifiedMelExtractor, _ samples: [Float]
    )
        async throws -> (MLMultiArray, Int)
    {
        let padded = samples + [Float](repeating: 0, count: 240_000 - samples.count)
        let (mel, length) = try extractor.features(window: padded, validCount: samples.count)
        let output = try await encoder.prediction(
            from: UnifiedEncoderFeatureProvider(mel: mel, melLength: length))
        let encoded = try #require(output.featureValue(for: "encoder")?.multiArrayValue)
        let frames = try #require(output.featureValue(for: "encoder_length")?.multiArrayValue)[0]
        return (encoded, min(frames.intValue, encoded.shape[2].intValue))
    }

    @Test func aGraphsCost() async throws {
        let directory = try #require(Self.model())
        let before = footprint()
        let building = Self.clock.now
        let pair = try pairLoop(directory)
        let first = ms(Self.clock.now - building)
        let built = footprint()
        pair.reset()
        for _ in 0..<100 {
            try pair.predict()
            try pair.joint.run()
        }
        let ran = footprint()
        print(
            "BENCH memory of the pair, nothing built before: footprint \(fixed(before)) MB, grew \(fixed(built - before)) MB built and \(fixed(ran - before)) MB after 100 runs; first build \(fixed(first)) ms"
        )
        let second = try pairLoop(directory)
        second.reset()
        try second.predict()
        try second.joint.run()
        let start = footprint()
        print("BENCH memory of a second pair beside it: \(fixed(start - ran)) MB")
        let loading = Self.clock.now
        let present = PresentLoop(try await Self.present(directory))
        let took = ms(Self.clock.now - loading)
        let held = footprint()
        let encoded = try MLMultiArray(shape: [1, 1024, 188], dataType: .float32)
        encoded.withUnsafeMutableBytes { bytes, _ in
            _ = memset(bytes.baseAddress!, 0, bytes.count)
        }
        _ = try present.decode(encoded, 0..<100)
        let used = footprint()
        let again = PresentLoop(try await Self.present(directory))
        _ = try again.decode(encoded, 0..<100)
        print(
            "BENCH Core ML pair: loaded in \(fixed(took)) ms, footprint grew \(fixed(held - start)) MB loaded and \(fixed(used - start)) MB after 100 frames; a second one \(fixed(footprint() - used)) MB"
        )
        withExtendedLifetime((pair, second, present, again)) {}
    }

    @Test func bLoopsInRandomOrder() async throws {
        let directory = try #require(Self.model())
        let encoder = try await Self.whole(directory)
        let extractor = UnifiedMelExtractor(windowSamples: 240_000)
        let loops: [(String, any Greedy)] = [
            ("Core ML", PresentLoop(try await Self.present(directory))),
            (
                "both threaded",
                try GraphLoop(directory, predictorOneThread: false, jointOneThread: false)
            ),
            ("pair", try pairLoop(directory)),
        ]
        let speech = try Self.speech(try #require(try Self.speechFiles().first))
        for seconds in [3.0, 14.9] {
            let (encoded, frames) = try await Self.encode(
                encoder, extractor, Array(speech[..<Int(seconds * 16_000)]))
            var times = [[Double]](repeating: [], count: loops.count)
            var tokens = 0
            for round in 0..<105 {
                for index in loops.indices.shuffled() {
                    loops[index].1.reset()
                    let started = Self.clock.now
                    tokens = try loops[index].1.decode(encoded, 0..<frames).count
                    if round > 4 { times[index].append(ms(Self.clock.now - started)) }
                }
            }
            for (index, (name, _)) in loops.enumerated() {
                print(
                    "BENCH decode \(seconds) s, \(tokens) tokens, \(name): \(spread(times[index]))")
            }
        }
    }

    private static func recognizer(
        _ directory: URL, _ split: SplitWhole, pair: Bool, heard: Heard? = nil
    ) -> UnifiedRecognizer {
        UnifiedRecognizer(
            modelsDirectory: directory,
            loadLive: { @concurrent _, latency in
                let found = LiveUnifiedEngine.streamingEncoder(
                    in: directory, contextSuffix: latency.rawValue)!
                let configuration = MLModelConfiguration()
                configuration.computeUnits = .cpuAndNeuralEngine
                if let function = found.function { configuration.functionName = function }
                let model = try await MLModel.load(
                    contentsOf: found.url, configuration: configuration)
                let vocab = directory.appending(path: ModelNames.ParakeetUnified.vocab)
                if let heard {
                    let now = try await ModelWorkBenchmark.present(directory)
                    let graphs = try PairDecoder(directory)
                    return try LiveUnifiedEngine(
                        config: latency.config, encoder: model,
                        decoder: pair ? BothLive(graphs, now, heard) : BothLive(now, graphs, heard),
                        vocab: vocab)
                }
                if pair {
                    return try LiveUnifiedEngine(
                        config: latency.config, encoder: model,
                        decoder: PairDecoder(directory), vocab: vocab)
                }
                let decoder = try await ModelWorkBenchmark.present(directory)
                return try LiveUnifiedEngine(
                    config: latency.config, encoder: model, decoder: decoder, vocab: vocab)
            },
            loadWhole: { @concurrent _ in
                _ = try await split.transcribeWithTimings([Float](repeating: 0, count: 16_000))
                return split
            })
    }

    private static func take(
        _ recognizer: UnifiedRecognizer, _ samples: [Float]
    ) async throws -> (wait: Double, text: String, pasted: String) {
        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        let shown = Task.detached { for try await _ in updates {} }
        let began = clock.now
        var released = began
        for start in stride(from: 0, to: samples.count, by: 320) {
            try await Task.sleep(
                until: began + .seconds(Double(start) / 16_000), clock: .continuous)
            if start + 320 >= samples.count {
                released = clock.now
                await recognizer.released()
            }
            let part = samples[start..<min(start + 320, samples.count)]
            let buffer = try #require(
                AVAudioPCMBuffer(
                    pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(part.count)))
            buffer.frameLength = AVAudioFrameCount(part.count)
            for (offset, sample) in part.enumerated() {
                buffer.floatChannelData![0][offset] = sample
            }
            await recognizer.feed(
                CapturedBuffer(
                    buffer: buffer,
                    time: AVAudioTime(sampleTime: AVAudioFramePosition(start), atRate: 16_000),
                    level: AudioLevel(measuring: buffer)))
        }
        let text = try await recognizer.finish()
        let wait = ms(clock.now - released)
        let pasted = await recognizer.lastPasted
        await recognizer.untilPutAway()
        _ = await shown.result
        return (wait, text, pasted?.rawValue ?? "none")
    }

    @Test func cReleaseToText() async throws {
        struct Seen {
            var wait: [Double] = []
            var encode: [Double] = []
            var decode: [Double] = []
            var pasted: [String: Int] = [:]
        }
        let directory = try #require(Self.model())
        let now = try await SplitWhole(directory, pair: false)
        let pair = try await SplitWhole(directory, pair: true)
        let splits = [now, pair]
        let recognizers = [
            Self.recognizer(directory, now, pair: false),
            Self.recognizer(directory, pair, pair: true),
        ]
        let files = try Self.speechFiles().filter { $0.contains("-180") }
        let first = try Self.speech(try #require(files.first))
        for recognizer in recognizers {
            await recognizer.setRollingPass(true)
            await recognizer.warmUp()
            _ = try await Self.take(recognizer, Array(first.prefix(48_000)))
        }
        var seen: [Int: [Seen]] = [:]
        var gains: [Int: [Double]] = [:]
        var same = 0
        var takes: [(seconds: Int, file: String)] = []
        for seconds in [3, 10, 20] {
            for index in 0..<12 { takes.append((seconds, files[index % files.count])) }
        }
        for take in takes.shuffled() {
            let samples = Array(try Self.speech(take.file).prefix(take.seconds * 16_000))
            var heard = ["", ""]
            var waits = [0.0, 0.0]
            for arm in [0, 1].shuffled() {
                let result = try await Self.take(recognizers[arm], samples)
                let last = await splits[arm].last()
                heard[arm] = result.text
                waits[arm] = result.wait
                var arms = seen[take.seconds] ?? [Seen(), Seen()]
                arms[arm].wait.append(result.wait)
                arms[arm].encode.append(last.encode)
                arms[arm].decode.append(last.decode)
                arms[arm].pasted[result.pasted, default: 0] += 1
                seen[take.seconds] = arms
            }
            if heard[0] == heard[1] { same += 1 }
            gains[take.seconds, default: []].append(waits[0] - waits[1])
        }
        for seconds in [3, 10, 20] {
            for (arm, name) in ["Core ML", "pair"].enumerated() {
                let part = try #require(seen[seconds])[arm]
                print(
                    "BENCH release to text, \(seconds) s, \(name): \(spread(part.wait)); last window encoder \(spread(part.encode)); decode \(spread(part.decode)); pasted \(part.pasted)"
                )
            }
            let sorted = try #require(gains[seconds]).sorted()
            let all = sorted.map { fixed($0, 0) }.joined(separator: " ")
            print(
                "BENCH wait saved by the pair, same take, \(seconds) s: median \(fixed(sorted[sorted.count / 2], 0)) ms, all \(all)"
            )
        }
        print("BENCH release to text: \(same) of \(takes.count) takes with the same text")
    }

    @Test func eTexts() async throws {
        let directory = try #require(Self.model())
        let names = ["Core ML", "Core ML again", "pair"]
        let logs = names.map { _ in Heard() }
        var recognizers: [UnifiedRecognizer] = []
        for (arm, log) in logs.enumerated() {
            let split = try await SplitWhole(directory, pair: arm == 2, heard: log)
            recognizers.append(Self.recognizer(directory, split, pair: arm == 2, heard: log))
        }
        let files = try Self.speechFiles().filter { $0.contains("-180") }
        let first = try Self.speech(try #require(files.first))
        for recognizer in recognizers {
            await recognizer.setRollingPass(true)
            await recognizer.warmUp()
            _ = try await Self.take(recognizer, Array(first.prefix(48_000)))
        }
        var takes: [(seconds: Int, file: String)] = []
        for seconds in [3, 10, 20] {
            for index in 0..<12 { takes.append((seconds, files[index % files.count])) }
        }
        var whole = 0
        var live = 0
        var differing: [String] = []
        var counts: [String: [Int]] = [:]
        for take in takes.shuffled() {
            let samples = Array(try Self.speech(take.file).prefix(take.seconds * 16_000))
            var texts = ["", "", ""]
            var pasted = ["", "", ""]
            for arm in names.indices.shuffled() {
                logs[arm].clear()
                let result = try await Self.take(recognizers[arm], samples)
                texts[arm] = result.text
                pasted[arm] = result.pasted
                let sum = logs[arm].sum
                whole += sum.windows.count
                live += sum.live
                differing += sum.differing.map { "\(names[arm]), \(take): \($0)" }
            }
            for (a, b) in [(0, 1), (0, 2), (1, 2)] {
                let sameWindows = logs[a].sum.windows == logs[b].sum.windows
                let sameText = texts[a] == texts[b]
                var row = counts["\(names[a]) and \(names[b])"] ?? [0, 0, 0, 0]
                row[(sameText ? 0 : 2) + (sameWindows ? 0 : 1)] += 1
                counts["\(names[a]) and \(names[b])"] = row
                guard !sameText else { continue }
                let left = texts[a].split(separator: " ")
                let right = texts[b].split(separator: " ")
                let at = zip(left, right).enumerated().first { $0.element.0 != $0.element.1 }?
                    .offset
                let from = max(0, (at ?? min(left.count, right.count)) - 2)
                print(
                    "BENCH other text, \(names[a]) and \(names[b]), \(take.file) \(take.seconds) s: [\(left.dropFirst(from).prefix(7).joined(separator: " "))] [\(right.dropFirst(from).prefix(7).joined(separator: " "))], pasted \(pasted[a]) \(pasted[b]), windows \(logs[a].sum.seconds.map { fixed($0) }) \(logs[b].sum.seconds.map { fixed($0) })"
                )
            }
        }
        for (name, row) in counts.sorted(by: { $0.key < $1.key }) {
            print(
                "BENCH texts, \(name): same text \(row[0]) with the same windows and \(row[1]) with other windows; other text \(row[2]) with the same windows and \(row[3]) with other windows"
            )
        }
        print(
            "BENCH both loops on every window of those takes: \(whole) whole windows, \(live) live decodes, \(differing.count) differing"
        )
        for line in differing.prefix(10) { print("BENCH differs in a take, \(line)") }
    }

    @Test func dIdentity() async throws {
        let directory = try #require(Self.model())
        let encoder = try await Self.whole(directory)
        let extractor = UnifiedMelExtractor(windowSamples: 240_000)
        let present = PresentLoop(try await Self.present(directory))
        let again = PresentLoop(try await Self.present(directory))
        let candidates: [(String, any Greedy)] = [
            (
                "both threaded",
                try GraphLoop(directory, predictorOneThread: false, jointOneThread: false)
            ),
            ("pair", try pairLoop(directory)),
        ]
        let files = try Self.speechFiles()
        var pieces: [Piece] = []
        for (index, file) in files.enumerated() {
            pieces += Identity.pieces(
                of: try Self.speech(file), file, count: 1080 / files.count + 1,
                seed: UInt64(index + 1))
        }
        pieces += Identity.speechless()
        var kinds: [String: Int] = [:]
        var tokens = 0
        var speechlessTokens = 0
        var controls = 0
        var failed: [String: Int] = [:]
        func judge(
            _ name: String, _ now: [UnifiedRnntDecoder.Emission],
            _ other: [UnifiedRnntDecoder.Emission], _ piece: Piece
        ) {
            guard let difference = Identity.difference(now, other) else { return }
            failed[name, default: 0] += 1
            guard failed[name, default: 0] <= 8 else { return }
            print(
                "BENCH differs, \(name), \(piece.label), carried \(piece.carries), stepped \(piece.stepped): \(difference)"
            )
        }
        var kept: [(MLMultiArray, Int, [UnifiedRnntDecoder.Emission], Piece)] = []
        for (index, piece) in pieces.enumerated() {
            let (encoded, frames) = try await Self.encode(encoder, extractor, piece.samples)
            let now = try Identity.hear(present, encoded, frames, piece)
            for (name, loop) in candidates {
                judge(name, now, try Identity.hear(loop, encoded, frames, piece), piece)
            }
            if !piece.carries, index % 4 == 0 {
                controls += 1
                judge("Core ML again", now, try Identity.hear(again, encoded, frames, piece), piece)
            }
            if !piece.carries, index % 5 == 0 { kept.append((encoded, frames, now, piece)) }
            tokens += now.count
            if piece.kind == "no speech" { speechlessTokens += now.count }
            kinds[piece.kind, default: 0] += 1
        }
        let carried = pieces.filter(\.carries).count
        let stepped = pieces.filter(\.stepped).count
        print(
            "BENCH identity, quiet machine: \(pieces.count) windows, \(tokens) tokens (\(speechlessTokens) without speech), \(files.count) voice files, \(kinds), \(carried) carried, \(stepped) stepped, \(controls) also on a second Core ML load; differing windows \(failed)"
        )
        let cores = ProcessInfo.processInfo.activeProcessorCount
        for burning in [cores, cores * 3] {
            failed = [:]
            let burners = Burners(burning)
            defer { burners.stop() }
            let loops: [(String, any Greedy)] = [("Core ML", present)] + candidates
            var times = [[Double]](repeating: [], count: loops.count)
            for (encoded, frames, now, piece) in kept {
                for index in loops.indices.shuffled() {
                    let started = Self.clock.now
                    let heard = try Identity.hear(loops[index].1, encoded, frames, piece)
                    times[index].append(ms(Self.clock.now - started))
                    judge(loops[index].0, now, heard, piece)
                }
            }
            print(
                "BENCH identity, \(burning) busy threads on \(cores) cores: \(kept.count) windows, differing windows \(failed)"
            )
            for (index, (name, _)) in loops.enumerated() {
                print(
                    "BENCH decode under \(burning) busy threads, \(name): \(spread(times[index]))")
            }
        }
    }
}

@Suite(.serialized, .enabled(if: checks))
struct DecodeLoopCheck {
    static let said = """
        Please move the garden meeting to Friday at half past three. We could also paint a small \
        kettle near the window, then walk to the lake if the weather stays dry. The invoice for one \
        hundred and forty two dollars went out on the ninth of March. If the server returns a four \
        oh four, retry twice, then show the error page. There were seventeen boxes in the attic, \
        and three of them were full of maps. He said, wait, no, start over. Remember to water the \
        tomatoes, feed the cat, and lock the back door.
        """

    static func speak(_ rate: Int, into folder: URL) async throws -> [Float] {
        let file = folder.appending(path: "\(rate).wav")
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = [
            "-r", "\(rate)", "-o", file.path(percentEncoded: false),
            "--data-format=LEF32@16000", said,
        ]
        try await withCheckedThrowingContinuation { (ended: CheckedContinuation<Void, any Error>) in
            say.terminationHandler = { _ in ended.resume() }
            do {
                try say.run()
            } catch {
                say.terminationHandler = nil
                ended.resume(throwing: error)
            }
        }
        return try ModelWorkBenchmark.samples(of: file)
    }

    @Test func theLoopsHearTheSame() async throws {
        let models = try #require(ProcessInfo.processInfo.environment["AWAAZ_ENGLISH_MODELS"])
        let directory = URL(filePath: models)
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-decode-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = try await ModelWorkBenchmark.whole(directory)
        let extractor = UnifiedMelExtractor(windowSamples: 240_000)
        let present = PresentLoop(try await ModelWorkBenchmark.present(directory))
        let pair = try pairLoop(directory)
        var pieces = Identity.speechless()
        for rate in [140, 180, 240] {
            let speech = try await Self.speak(rate, into: folder)
            try #require(speech.count > 240_000)
            pieces += Identity.pieces(of: speech, "\(rate)", count: 120, seed: UInt64(rate))
        }
        var same = true
        var tokens = 0
        var times: [String: [Double]] = [:]
        for piece in pieces {
            let began = ModelWorkBenchmark.clock.now
            let (encoded, frames) = try await ModelWorkBenchmark.encode(
                encoder, extractor, piece.samples)
            times["encoder", default: []].append(ms(ModelWorkBenchmark.clock.now - began))
            var heard: [[UnifiedRnntDecoder.Emission]] = [[], []]
            for index in [0, 1].shuffled() {
                let loop: any Greedy = index == 0 ? present : pair
                let started = ModelWorkBenchmark.clock.now
                heard[index] = try Identity.hear(loop, encoded, frames, piece)
                let took = ms(ModelWorkBenchmark.clock.now - started)
                if piece.samples.count > 230_000 {
                    times[index == 0 ? "decode now" : "decode pair", default: []].append(took)
                }
            }
            tokens += heard[0].count
            if Identity.difference(heard[0], heard[1]) != nil { same = false }
        }
        let passed = same && tokens > 1000
        print("DECODE CHECK \(passed ? "PASS" : "FAIL")")
        for (name, taken) in times.sorted(by: { $0.key < $1.key }) {
            print("DECODE CHECK \(name): \(spread(taken))")
        }
        #expect(passed)
    }
}
