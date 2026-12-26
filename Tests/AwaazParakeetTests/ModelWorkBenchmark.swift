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

private struct Tally {
    var liveRuns = 0
    var liveMs = 0.0
    var liveJoint = 0
    var livePredict = 0
    var liveDecodeMs = 0.0
    var wholeRuns = 0
    var wholeMs = 0.0
    var wholeSeconds = 0.0
    var wholeJoint = 0
    var wholePredict = 0
    var fed = 0.0
    var windows: [WindowRun] = []
}

private struct WindowRun {
    let began: ContinuousClock.Instant
    let took: Double
    let seconds: Double
    let fed: Double
}

private final class Counter: Sendable {
    private let held = Mutex(Tally())
    var tally: Tally { held.withLock { $0 } }
    func add(_ change: (inout Tally) -> Void) { held.withLock { change(&$0) } }
    func clear() { held.withLock { $0 = Tally() } }
}

private func ms(_ duration: Duration) -> Double { duration / .milliseconds(1) }

private func fixed(_ value: Double, _ digits: Int = 2) -> String {
    String(format: "%.\(digits)f", value)
}

private func cpuMs() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1000
        + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1000
}

private final class CountedEncoder: WindowEncoding, @unchecked Sendable {
    let model: MLModel?
    let counter: Counter

    init(_ model: MLModel?, _ counter: Counter) {
        self.model = model
        self.counter = counter
    }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        guard let model else {
            let encoded = try MLMultiArray(shape: [1, 1024, 84], dataType: .float32)
            encoded.withUnsafeMutableBytes { bytes, _ in
                _ = memset(bytes.baseAddress!, 0, bytes.count)
            }
            let length = try MLMultiArray(shape: [1], dataType: .int32)
            length[0] = 84
            return try MLDictionaryFeatureProvider(dictionary: [
                "encoder": MLFeatureValue(multiArray: encoded),
                "encoder_length": MLFeatureValue(multiArray: length),
            ])
        }
        let started = ContinuousClock.now
        let output = try await model.prediction(from: input)
        let took = ms(ContinuousClock.now - started)
        counter.add {
            $0.liveRuns += 1
            $0.liveMs += took
        }
        return output
    }
}

private final class CountedDecoder: WindowDecoding {
    let real: UnifiedRnntDecoder?
    let counter: Counter
    let empty: MLMultiArray

    init(_ real: UnifiedRnntDecoder?, _ counter: Counter) throws {
        self.real = real
        self.counter = counter
        self.empty = try MLMultiArray(shape: [1], dataType: .float32)
    }

    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        guard let real else { return [] }
        let started = ContinuousClock.now
        let emissions = try real.decode(
            encoded: encoded, frameRange: frameRange, globalFrameOffset: globalFrameOffset)
        let took = ms(ContinuousClock.now - started)
        counter.add {
            $0.liveJoint += frameRange.count + emissions.count
            $0.livePredict += 1 + emissions.count
            $0.liveDecodeMs += took
        }
        return emissions
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        real?.snapshot() ?? UnifiedRnntDecoder.Snapshot(token: 0, h: empty, c: empty)
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) { real?.restore(snapshot) }
    func reset() throws { try real?.reset() }
}

private struct CountedWhole: WholeTakeHearing {
    let engine: any WholeTakeHearing
    let counter: Counter

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        let started = ContinuousClock.now
        let heard = try await engine.transcribeWithTimings(samples)
        let took = ms(ContinuousClock.now - started)
        counter.add {
            $0.wholeRuns += 1
            $0.wholeMs += took
            $0.wholeSeconds += Double(samples.count) / 16_000
            $0.wholeJoint += samples.count / 1280 + heard.tokenTimings.count
            $0.wholePredict += 1 + heard.tokenTimings.count
            $0.windows.append(
                WindowRun(
                    began: started, took: took, seconds: Double(samples.count) / 16_000,
                    fed: $0.fed))
        }
        return heard
    }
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

    init(_ directory: URL, oneThread: Bool) throws {
        let names = ModelNames.ParakeetUnified.self
        predictor = try GraphRunner(
            directory.appending(path: names.decoderFile), oneThread: oneThread)
        joint = try GraphRunner(
            directory.appending(path: names.jointDecisionFile), oneThread: oneThread)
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
private final class PlainLoop: Greedy {
    let embed: UnsafeMutableBufferPointer<Float>
    var gates:
        [(weight: UnsafeMutableBufferPointer<Float>, bias: UnsafeMutableBufferPointer<Float>)]
    let encoderWeight: UnsafeMutableBufferPointer<Float>
    let encoderBias: UnsafeMutableBufferPointer<Float>
    let predictorWeight: UnsafeMutableBufferPointer<Float>
    let predictorBias: UnsafeMutableBufferPointer<Float>
    let outWeight: UnsafeMutableBufferPointer<Float>
    let outBias: UnsafeMutableBufferPointer<Float>
    let ahead: Int
    let kept: GraphLoop?

    var before = (h: floats(1280), c: floats(1280))
    var after = (h: floats(1280), c: floats(1280))
    let joined = floats(1280)
    let gate = floats(2560)
    let predicted = floats(640)
    let frames = floats(1024 * 188)
    let projected = floats(640 * 188)
    let hidden = floats(640 * 16)
    let logits = floats(1025 * 16)
    var last = 1024

    static func weights(
        _ model: URL, at offset: Int, count: Int
    ) throws
        -> UnsafeMutableBufferPointer<Float>
    {
        let data = try Data(contentsOf: model.appending(path: "weights/weight.bin"))
        let start = data.withUnsafeBytes {
            Int($0.loadUnaligned(fromByteOffset: offset + 16, as: UInt64.self))
        }
        let result = floats(count)
        data.withUnsafeBytes { bytes in
            for index in 0..<count {
                result[index] = Float(
                    bytes.loadUnaligned(fromByteOffset: start + index * 2, as: Float16.self))
            }
        }
        return result
    }

    init(_ directory: URL, ahead: Int, predictor: GraphLoop?) throws {
        let names = ModelNames.ParakeetUnified.self
        let decoder = directory.appending(path: names.decoderFile)
        let joint = directory.appending(path: names.jointDecisionFile)
        self.ahead = ahead
        kept = predictor
        embed = try Self.weights(decoder, at: 64, count: 1025 * 640)
        gates = []
        for (input, state, bias) in [
            (1_312_128, 4_588_992, 7_865_856), (7_871_040, 11_147_904, 14_424_768),
        ] {
            let fromInput = try Self.weights(decoder, at: input, count: 2560 * 640)
            let fromState = try Self.weights(decoder, at: state, count: 2560 * 640)
            let both = floats(2560 * 1280)
            for row in 0..<2560 {
                for column in 0..<640 {
                    both[row * 1280 + column] = fromInput[row * 640 + column]
                    both[row * 1280 + 640 + column] = fromState[row * 640 + column]
                }
            }
            fromInput.deallocate()
            fromState.deallocate()
            gates.append((both, try Self.weights(decoder, at: bias, count: 2560)))
        }
        encoderWeight = try Self.weights(joint, at: 64, count: 640 * 1024)
        encoderBias = try Self.weights(joint, at: 1_310_848, count: 640)
        predictorWeight = try Self.weights(joint, at: 1_312_192, count: 640 * 640)
        predictorBias = try Self.weights(joint, at: 2_131_456, count: 640)
        outWeight = try Self.weights(joint, at: 2_132_800, count: 1025 * 640)
        outBias = try Self.weights(joint, at: 3_444_864, count: 1025)
    }

    func reset() {
        for buffer in [before.h, before.c] { buffer.update(repeating: 0) }
        last = 1024
    }

    private func layer(_ index: Int) {
        let h = before.h.baseAddress! + index * 640
        let c = before.c.baseAddress! + index * 640
        let nextH = after.h.baseAddress! + index * 640
        let nextC = after.c.baseAddress! + index * 640
        (joined.baseAddress! + 640).update(from: h, count: 640)
        let gate = self.gate.baseAddress!
        gate.update(from: gates[index].bias.baseAddress!, count: 2560)
        cblas_sgemv(
            CblasRowMajor, CblasNoTrans, 2560, 1280, 1, gates[index].weight.baseAddress!, 1280,
            joined.baseAddress!, 1, 1, gate, 1)
        var sigmoids = Int32(1920)
        var negative = Float(-1)
        var one = Float(1)
        vDSP_vsmul(gate, 1, &negative, gate, 1, 1920)
        vvexpf(gate, gate, &sigmoids)
        vDSP_vsadd(gate, 1, &one, gate, 1, 1920)
        vvrecf(gate, gate, &sigmoids)
        var cells = Int32(640)
        vvtanhf(gate + 1920, gate + 1920, &cells)
        for unit in 0..<640 {
            nextC[unit] = gate[640 + unit] * c[unit] + gate[unit] * gate[1920 + unit]
        }
        vvtanhf(nextH, nextC, &cells)
        vDSP_vmul(nextH, 1, gate + 1280, 1, nextH, 1, 640)
    }

    func predict() throws {
        let output: UnsafeMutablePointer<Float>
        if let kept {
            kept.last = Int32(last)
            kept.before.h.baseAddress!.update(from: before.h.baseAddress!, count: 1280)
            kept.before.c.baseAddress!.update(from: before.c.baseAddress!, count: 1280)
            try kept.predict()
            after.h.baseAddress!.update(from: kept.after.h.baseAddress!, count: 1280)
            after.c.baseAddress!.update(from: kept.after.c.baseAddress!, count: 1280)
            output = kept.output.baseAddress!
        } else {
            joined.baseAddress!.update(from: embed.baseAddress! + last * 640, count: 640)
            layer(0)
            joined.baseAddress!.update(from: after.h.baseAddress!, count: 640)
            layer(1)
            output = after.h.baseAddress! + 640
        }
        predicted.baseAddress!.update(from: predictorBias.baseAddress!, count: 640)
        cblas_sgemv(
            CblasRowMajor, CblasNoTrans, 640, 640, 1, predictorWeight.baseAddress!, 640, output, 1,
            1, predicted.baseAddress!, 1)
    }
    private func score(_ first: Int, _ count: Int) {
        var zero = Float(0)
        for row in 0..<count {
            let into = hidden.baseAddress! + row * 640
            vDSP_vadd(
                projected.baseAddress! + (first + row) * 640, 1, predicted.baseAddress!, 1, into, 1,
                640)
            vDSP_vthres(into, 1, &zero, into, 1, 640)
            (logits.baseAddress! + row * 1025).update(from: outBias.baseAddress!, count: 1025)
        }
        if count == 1 {
            cblas_sgemv(
                CblasRowMajor, CblasNoTrans, 1025, 640, 1, outWeight.baseAddress!, 640,
                hidden.baseAddress!, 1, 1, logits.baseAddress!, 1)
        } else {
            cblas_sgemm(
                CblasRowMajor, CblasNoTrans, CblasTrans, Int32(count), 1025, 640, 1,
                hidden.baseAddress!, 640, outWeight.baseAddress!, 640, 1, logits.baseAddress!, 1025)
        }
    }

    private func emission(
        _ row: Int, token: Int, top: Float, frame: Int
    )
        -> UnifiedRnntDecoder.Emission
    {
        let line = logits.baseAddress! + row * 1025
        var sum = Float(0)
        for index in 0..<1025 { sum += exp(line[index] - top) }
        var ids: [Int] = []
        var values: [Float] = []
        for index in 0..<1025 {
            let value = line[index]
            if values.count == 8, value <= values[7] { continue }
            let place = values.firstIndex { $0 < value } ?? values.count
            values.insert(value, at: place)
            ids.insert(index, at: place)
            if values.count > 8 {
                values.removeLast()
                ids.removeLast()
            }
        }
        return UnifiedRnntDecoder.Emission(
            token: token, frame: frame, prob: 1 / sum,
            alternatives: UnifiedRnntDecoder.alternatives(
                ids: ids, logits: values, emitted: token, prob: 1 / sum, blank: 1024))
    }

    func decode(
        _ encoded: MLMultiArray, _ range: Range<Int>
    ) throws
        -> [UnifiedRnntDecoder.Emission]
    {
        let source = encoded.dataPointer.assumingMemoryBound(to: Float.self)
        let across = encoded.strides[1].intValue
        let along = encoded.strides[2].intValue
        let count = range.count
        for (row, frame) in range.enumerated() {
            cblas_scopy(
                1024, source + frame * along, Int32(across), frames.baseAddress! + row * 1024, 1)
            (projected.baseAddress! + row * 640).update(
                from: encoderBias.baseAddress!, count: 640)
        }
        cblas_sgemm(
            CblasRowMajor, CblasNoTrans, CblasTrans, Int32(count), 640, 1024, 1,
            frames.baseAddress!, 1024, encoderWeight.baseAddress!, 1024, 1, projected.baseAddress!,
            640)
        var emissions: [UnifiedRnntDecoder.Emission] = []
        try predict()
        var row = 0
        var said = 0
        while row < count {
            let scored = min(ahead, count - row)
            score(row, scored)
            var line = 0
            while line < scored {
                var top = Float(0)
                var token = vDSP_Length(0)
                vDSP_maxvi(logits.baseAddress! + line * 1025, 1, &top, &token, 1025)
                if token != 1024 {
                    emissions.append(
                        emission(
                            line, token: Int(token), top: top, frame: range.lowerBound + row + line)
                    )
                    said += 1
                    last = Int(token)
                    swap(&before, &after)
                    try predict()
                    if said == 10 {
                        said = 0
                        line += 1
                    }
                    break
                }
                said = 0
                line += 1
            }
            row += line
        }
        return emissions
    }
}

private final class MixedLoop: Greedy {
    let graphs: GraphLoop
    let predictor: MLModel
    let joint: MLModel
    let graphJoint: Bool

    init(_ directory: URL, graphJoint: Bool) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let names = ModelNames.ParakeetUnified.self
        predictor = try MLModel(
            contentsOf: directory.appending(path: names.decoderFile), configuration: configuration)
        joint = try MLModel(
            contentsOf: directory.appending(path: names.jointDecisionFile),
            configuration: configuration)
        graphs = try GraphLoop(directory, oneThread: true)
        self.graphJoint = graphJoint
    }

    func reset() { graphs.reset() }

    private func array(
        _ shape: [NSNumber], _ from: UnsafeMutableBufferPointer<Float>
    ) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape, dataType: .float32)
        array.dataPointer.assumingMemoryBound(to: Float.self).update(
            from: from.baseAddress!, count: from.count)
        return array
    }

    private func take(
        _ name: String, _ output: any MLFeatureProvider, _ into: UnsafeMutableBufferPointer<Float>
    ) throws {
        let array = try #require(output.featureValue(for: name)?.multiArrayValue)
        for index in 0..<into.count { into[index] = array[index].floatValue }
    }

    private func predict() throws {
        guard graphJoint else { return try graphs.predict() }
        let token = try MLMultiArray(shape: [1, 1], dataType: .int32)
        token[0] = NSNumber(value: graphs.last)
        let one = try MLMultiArray(shape: [1], dataType: .int32)
        one[0] = 1
        let output = try predictor.prediction(
            from: UnifiedDecoderFeatureProvider(
                targets: token, targetLength: one, hIn: try array([2, 1, 640], graphs.before.h),
                cIn: try array([2, 1, 640], graphs.before.c)))
        try take("decoder", output, graphs.output)
        try take("h_out", output, graphs.after.h)
        try take("c_out", output, graphs.after.c)
    }

    private func score() throws {
        guard !graphJoint else { return try graphs.joint.run() }
        let output = try joint.prediction(
            from: UnifiedJointDecisionFeatureProvider(
                encoderStep: try array([1, 1024, 1], graphs.step),
                decoderStep: try array([1, 640, 1], graphs.output)))
        try take("token_prob", output, graphs.prob)
        try take("top_k_logits", output, graphs.topLogits)
        let ids = try #require(output.featureValue(for: "top_k_ids")?.multiArrayValue)
        for index in 0..<64 { graphs.topIDs[index] = ids[index].int32Value }
        graphs.id[0] = try #require(output.featureValue(for: "token_id")?.multiArrayValue)[0]
            .int32Value
    }

    func decode(
        _ encoded: MLMultiArray, _ range: Range<Int>
    ) throws -> [UnifiedRnntDecoder.Emission] {
        var emissions: [UnifiedRnntDecoder.Emission] = []
        try predict()
        for frame in range {
            for index in 0..<1024 {
                graphs.step[index] =
                    encoded.dataPointer.assumingMemoryBound(to: Float.self)[
                        index * encoded.strides[1].intValue + frame * encoded.strides[2].intValue]
            }
            for _ in 0..<10 {
                try score()
                guard graphs.id[0] != 1024 else { break }
                emissions.append(
                    UnifiedRnntDecoder.Emission(
                        token: Int(graphs.id[0]), frame: frame, prob: graphs.prob[0],
                        alternatives: UnifiedRnntDecoder.alternatives(
                            ids: (0..<8).map { Int(graphs.topIDs[$0]) },
                            logits: (0..<8).map { graphs.topLogits[$0] },
                            emitted: Int(graphs.id[0]), prob: graphs.prob[0], blank: 1024)))
                graphs.last = graphs.id[0]
                swap(&graphs.before, &graphs.after)
                try predict()
            }
        }
        return emissions
    }
}

private enum LoopKind: String {
    case present = "present loop"
    case graph = "BNNS loop"
    case plain = "BLAS loop"
}

private actor SplitWhole: WholeTakeHearing {
    let encoder: MLModel
    let extractor = UnifiedMelExtractor(windowSamples: 240_000)
    let loop: any Greedy
    let tokenizer: Tokenizer
    private(set) var encodeMs: [Double] = []
    private(set) var decodeMs: [Double] = []

    init(_ directory: URL, _ kind: LoopKind) async throws {
        encoder = try await ModelWorkBenchmark.whole(directory)
        switch kind {
        case .present: loop = PresentLoop(try await ModelWorkBenchmark.present(directory))
        case .graph: loop = try GraphLoop(directory, oneThread: true)
        case .plain: loop = try PlainLoop(directory, ahead: 8, predictor: nil)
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
        encodeMs.append(ms(encodedAt - began))
        decodeMs.append(ms(ModelWorkBenchmark.clock.now - encodedAt))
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

    func last() -> (encode: Double, decode: Double) {
        (encodeMs.last ?? 0, decodeMs.last ?? 0)
    }
}

@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct ModelWorkBenchmark {
    static let clock = ContinuousClock()

    static func say(_ name: String, _ times: [Double]) {
        let sorted = times.sorted()
        guard let last = sorted.last else { return }
        print(
            "BENCH \(name): median \(fixed(sorted[sorted.count / 2], 3)) ms, worst \(fixed(last, 3)) ms, n \(times.count)"
        )
    }

    static func model() -> URL? {
        ProcessInfo.processInfo.environment["AWAAZ_BENCH_MODEL"].map { URL(filePath: $0) }
    }

    static func speech(_ name: String) throws -> [Float] {
        let folder = try #require(ProcessInfo.processInfo.environment["AWAAZ_BENCH_SPEECH"])
        let file = try AVAudioFile(forReading: URL(filePath: folder).appending(path: name))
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

    static func seeded(_ count: Int, _ seed: UInt64) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 23) - 1
        }
    }

    @Test func decodeLoops() async throws {
        let directory = try #require(Self.model())
        let encoder = try await Self.whole(directory)
        let extractor = UnifiedMelExtractor(windowSamples: 240_000)
        let present = PresentLoop(try await Self.present(directory))
        let loops: [(String, any Greedy)] = [
            ("present Core ML", present),
            ("Core ML loaded again", PresentLoop(try await Self.present(directory))),
            ("BNNS joint and Core ML predictor", try MixedLoop(directory, graphJoint: true)),
            ("Core ML joint and BNNS predictor", try MixedLoop(directory, graphJoint: false)),
            ("BNNS graph, one thread", try GraphLoop(directory, oneThread: true)),
            ("BNNS graph, threads", try GraphLoop(directory, oneThread: false)),
        ]
        let files = try Self.speechFiles()
        let first = try Self.speech(try #require(files.first))
        for seconds in [3.0, 14.9] {
            let (encoded, frames) = try await Self.encode(
                encoder, extractor, Array(first[..<Int(seconds * 16_000)]))
            for (name, loop) in loops {
                var times: [Double] = []
                for round in 0..<13 {
                    loop.reset()
                    let started = Self.clock.now
                    _ = try loop.decode(encoded, 0..<frames)
                    if round > 1 { times.append(ms(Self.clock.now - started)) }
                }
                Self.say("decode \(seconds) s, \(name)", times)
            }
        }
        let tokenizer = try Tokenizer(
            vocabPath: directory.appending(path: ModelNames.ParakeetUnified.vocab))
        try await Self.compare(encoder, extractor, present, loops, files, tokenizer)
    }

    static func split(_ directory: URL, _ speech: [Float]) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let names = ModelNames.ParakeetUnified.self
        let predictor = try MLModel(
            contentsOf: directory.appending(path: names.decoderFile), configuration: configuration)
        let joint = try MLModel(
            contentsOf: directory.appending(path: names.jointDecisionFile),
            configuration: configuration)
        func array(_ shape: [NSNumber], _ type: MLMultiArrayDataType) throws -> MLMultiArray {
            let array = try MLMultiArray(shape: shape, dataType: type)
            array.withUnsafeMutableBytes { bytes, _ in
                _ = memset(bytes.baseAddress!, 0, bytes.count)
            }
            return array
        }
        let state = UnifiedDecoderFeatureProvider(
            targets: try array([1, 1], .int32), targetLength: try array([1], .int32),
            hIn: try array([2, 1, 640], .float32), cIn: try array([2, 1, 640], .float32))
        let step = UnifiedJointDecisionFeatureProvider(
            encoderStep: try array([1, 1024, 1], .float32),
            decoderStep: try array([1, 640, 1], .float32))
        let graphs = try? GraphLoop(directory, oneThread: true)
        for (name, run) in [
            ("one Core ML predictor call", { _ = try predictor.prediction(from: state) }),
            ("one Core ML joint call", { _ = try joint.prediction(from: step) }),
            ("one BNNS predictor call", { _ = try graphs?.predictor.run() }),
            ("one BNNS joint call", { _ = try graphs?.joint.run() }),
        ] as [(String, () throws -> Void)] {
            graphs?.reset()
            try graphs?.predict()
            for _ in 0..<50 { try run() }
            let times = try (0..<400).map { _ in ms(try clock.measure(run)) }
            say(name, times)
        }
    }

    private static func compare(
        _ encoder: MLModel, _ extractor: UnifiedMelExtractor, _ present: PresentLoop,
        _ loops: [(String, any Greedy)], _ files: [String], _ tokenizer: Tokenizer
    ) async throws {
        struct Sum {
            var windows = 0
            var tokens = 0
            var otherText = 0
            var otherFrame = 0
            var worst = Float(0)
            var runnersUp = 0
        }
        var sums = [Sum](repeating: Sum(), count: loops.count)
        for file in files {
            let speech = try speech(file)
            for (loudness, carries) in [
                (Float(0), false), (0.01, false), (0.01, true), (0.05, false),
            ] {
                for (_, loop) in loops { loop.reset() }
                for start in stride(from: 0, to: speech.count - 48_000, by: 200_000) {
                    let end = min(start + 238_400, speech.count)
                    let noise = seeded(end - start, UInt64(start + 1))
                    let samples = zip(speech[start..<end], noise).map { $0 + loudness * $1 }
                    let (encoded, frames) = try await encode(encoder, extractor, samples)
                    if !carries { present.reset() }
                    let expected = try present.decode(encoded, 0..<frames)
                    for (index, (name, loop)) in loops.enumerated() where index > 0 {
                        if !carries { loop.reset() }
                        let heard = try loop.decode(encoded, 0..<frames)
                        sums[index].windows += 1
                        sums[index].tokens += expected.count
                        let sameText = heard.map(\.token) == expected.map(\.token)
                        if !sameText || heard.map(\.frame) != expected.map(\.frame) {
                            if sameText {
                                sums[index].otherFrame += 1
                            } else {
                                sums[index].otherText += 1
                            }
                            let at =
                                zip(heard, expected).enumerated().first {
                                    $0.element.0.token != $0.element.1.token
                                        || $0.element.0.frame != $0.element.1.frame
                                }?.offset ?? min(heard.count, expected.count)
                            let around = max(0, at - 3)
                            func words(_ said: [UnifiedRnntDecoder.Emission]) -> String {
                                said.dropFirst(around).prefix(8).map {
                                    "\(tokenizer.piece(forId: $0.token) ?? "?")@\($0.frame):\(fixed(Double($0.prob), 3))"
                                }.joined(separator: " ")
                            }
                            print(
                                "BENCH differs, \(name), \(file) at \(start / 16_000) s, noise \(loudness), state carried \(carries), same tokens \(sameText): now [\(words(expected))] candidate [\(words(heard))]"
                            )
                            continue
                        }
                        for (new, old) in zip(heard, expected) {
                            sums[index].worst = max(sums[index].worst, abs(new.prob - old.prob))
                            if new.alternatives.map(\.token) != old.alternatives.map(\.token) {
                                sums[index].runnersUp += 1
                            }
                        }
                    }
                }
            }
        }
        for (index, (name, _)) in loops.enumerated() where index > 0 {
            let sum = sums[index]
            print(
                "BENCH same as present, \(name): \(sum.windows) windows, \(sum.tokens) tokens, \(sum.otherText) windows with other tokens, \(sum.otherFrame) with only another frame, worst probability change \(sum.worst), \(sum.runnersUp) tokens with other runners-up"
            )
        }
    }

    private static func recognizer(
        _ directory: URL, _ counter: Counter, live: Bool, split: SplitWhole? = nil
    ) -> UnifiedRecognizer {
        UnifiedRecognizer(
            modelsDirectory: directory,
            loadLive: { @concurrent _, latency in
                let found = LiveUnifiedEngine.streamingEncoder(
                    in: directory, contextSuffix: latency.rawValue)!
                let configuration = MLModelConfiguration()
                configuration.computeUnits = .cpuAndNeuralEngine
                if let function = found.function { configuration.functionName = function }
                var model: MLModel?
                var decoder: UnifiedRnntDecoder?
                if live {
                    model = try await MLModel.load(
                        contentsOf: found.url, configuration: configuration)
                    decoder = try await ModelWorkBenchmark.present(directory)
                }
                return try LiveUnifiedEngine(
                    config: latency.config, encoder: CountedEncoder(model, counter),
                    decoder: CountedDecoder(decoder, counter),
                    vocab: directory.appending(path: ModelNames.ParakeetUnified.vocab))
            },
            loadWhole: { @concurrent _ in
                if let split {
                    _ = try await split.transcribeWithTimings(
                        [Float](repeating: 0, count: 16_000))
                    return CountedWhole(engine: split, counter: counter)
                }
                let engine = WholeUnifiedEngine()
                try await engine.loadModels(from: directory)
                _ = try await engine.transcribe([Float](repeating: 0, count: 16_000))
                return CountedWhole(engine: engine, counter: counter)
            })
    }

    private static func take(
        _ recognizer: UnifiedRecognizer, _ counter: Counter, _ samples: [Float], paced: Bool,
        _ name: String
    ) async throws -> String {
        counter.clear()
        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        let shown = Task.detached { for try await _ in updates {} }
        let began = clock.now
        var released = began
        let used = cpuMs()
        let chunk = paced ? 320 : 1600
        for start in stride(from: 0, to: samples.count, by: chunk) {
            if paced {
                try await Task.sleep(
                    until: began + .seconds(Double(start) / 16_000), clock: .continuous)
            }
            counter.add { $0.fed = Double(start + chunk) / 16_000 }
            if start + chunk >= samples.count {
                released = clock.now
                await recognizer.released()
            }
            let part = samples[start..<min(start + chunk, samples.count)]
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
        let ended = clock.now
        let text = try await recognizer.finish()
        let answered = clock.now
        let pasted = await recognizer.lastPasted
        await recognizer.untilPutAway()
        let cpu = cpuMs() - used
        _ = await shown.result
        let sum = counter.tally
        let seconds = Double(samples.count) / 16_000
        print(
            "BENCH \(name): fed in \(Int(ms(ended - began))) ms, end to text \(Int(ms(answered - ended))) ms, \(pasted?.rawValue ?? "none"), \(text.count) characters, CPU \(Int(cpu)) ms; live encoder \(sum.liveRuns) runs \(Int(sum.liveMs)) ms, live joint \(sum.liveJoint) predictor \(sum.livePredict) calls \(Int(sum.liveDecodeMs)) ms; whole \(sum.wholeRuns) windows over \(fixed(sum.wholeSeconds, 1)) s \(Int(sum.wholeMs)) ms, joint \(sum.wholeJoint) predictor \(sum.wholePredict) calls; per second of audio: encoder \(fixed(Double(sum.liveRuns + sum.wholeRuns) / seconds)), small calls \(fixed(Double(sum.liveJoint + sum.livePredict + sum.wholeJoint + sum.wholePredict) / seconds, 1))"
        )
        if paced, let last = sum.windows.last {
            let earlier = sum.windows.dropLast()
            let new = min(last.seconds, seconds - (earlier.last?.fed ?? 0))
            print(
                "BENCH \(name) release: release to text \(fixed(ms(answered - released), 0)) ms, last window began \(fixed(ms(last.began - released), 0)) ms after it and took \(fixed(last.took, 0)) ms over \(fixed(last.seconds, 1)) s, of which \(fixed(last.seconds - new, 1)) s an earlier rolling window heard; \(sum.windows.filter { $0.began >= released }.count) windows began after the release"
            )
        }
        return text
    }

    @Test func callsPerSecond() async throws {
        guard let directory = Self.model() else { return }
        let counter = Counter()
        let speech = try Self.speech(try #require(try Self.speechFiles().first))
        let recognizer = Self.recognizer(directory, counter, live: true)
        await recognizer.setRollingPass(true)
        await recognizer.warmUp()
        await recognizer.waitForWholeTake()
        let file = Array(speech[..<min(speech.count, 70 * 16_000)])
        let without = Self.recognizer(directory, counter, live: false)
        await without.setRollingPass(true)
        await without.warmUp()
        await without.waitForWholeTake()
        for _ in 0..<3 {
            let with = try await Self.take(
                recognizer, counter, file, paced: false, "file 70 s, as today")
            let alone = try await Self.take(
                without, counter, file, paced: false, "file 70 s, no live pass")
            print("BENCH file text same without the live pass: \(with == alone)")
        }
    }
}
