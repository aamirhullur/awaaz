// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedRnntDecoder.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: with a snapshot of the
// state, and the joint's runners-up.

@preconcurrency import CoreML
import Foundation

enum ASRError: Error {
    case notInitialized
    case processingFailed(String)
}

/// The greedy RNNT loop of Parakeet Unified 0.6B over its prediction network and its joint
/// decision model, which itself takes the argmax and its probability.
final class UnifiedRnntDecoder {
    struct Emission {
        let token: Int
        /// The encoder frame it was emitted at, from the stream's start.
        let frame: Int
        let prob: Float
        // ADR 0002 D193
        var alternatives: [(token: Int, prob: Float)] = []
    }

    /// The decoder between passes: its last token and the LSTM's state before that token.
    /// `decode` replaces the arrays and never writes into them, so a copy stays as it was.
    struct Snapshot {
        let token: Int32
        let h: MLMultiArray
        let c: MLMultiArray
    }

    // ADR 0002 D193
    static let alternativesKept = 3
    static let alternativesRead = 8
    static let alternativeFloor: Float = 0.01

    private static let blank: Int32 = 1024
    private static let maxSymbolsPerFrame = 10

    private let decoderModel: MLModel
    private let jointDecisionModel: MLModel
    private var state: Snapshot

    init(decoderModel: MLModel, jointDecisionModel: MLModel) throws {
        self.decoderModel = decoderModel
        self.jointDecisionModel = jointDecisionModel
        state = try Self.blankState()
    }

    private static func blankState() throws -> Snapshot {
        Snapshot(token: blank, h: try zeros(), c: try zeros())
    }

    private static func zeros() throws -> MLMultiArray {
        let zeros = try MLMultiArray(shape: [2, 1, 640], dataType: .float32)
        zeros.withUnsafeMutableBufferPointer(ofType: Float.self) { values, _ in
            values.update(repeating: 0)
        }
        return zeros
    }

    func snapshot() -> Snapshot { state }

    func restore(_ snapshot: Snapshot) {
        state = snapshot
    }

    func reset() throws {
        state = try Self.blankState()
    }

    /// Decodes the frames `frameRange` of `encoded`, `[1, D, T]`, whose first is the stream's
    /// `globalFrameOffset`. A pass that throws leaves the state as it was.
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [Emission] {
        var current = state
        var emissions: [Emission] = []
        var step = try runDecoder(from: current)
        for frame in frameRange {
            let encoderStep = try Self.step(of: encoded, at: frame)
            for _ in 0..<Self.maxSymbolsPerFrame {
                let joint = try jointDecisionModel.prediction(
                    from: MLDictionaryFeatureProvider(dictionary: [
                        "encoder_step": MLFeatureValue(multiArray: encoderStep),
                        "decoder_step": MLFeatureValue(multiArray: step.output),
                    ]))
                let token = try joint.array("token_id")[0].int32Value
                if token == Self.blank { break }
                let prob =
                    joint.featureValue(for: "token_prob")?.multiArrayValue?[0].floatValue ?? 0
                emissions.append(
                    Emission(
                        token: Int(token), frame: globalFrameOffset + frame, prob: prob,
                        alternatives: Self.alternatives(in: joint, after: token, prob: prob)))
                current = Snapshot(token: token, h: step.h, c: step.c)
                step = try runDecoder(from: current)
            }
        }
        state = current
        return emissions
    }

    // ADR 0002 D193
    private static func alternatives(
        in output: any MLFeatureProvider, after token: Int32, prob: Float
    ) -> [(token: Int, prob: Float)] {
        guard let ids = output.featureValue(for: "top_k_ids")?.multiArrayValue,
            let logits = output.featureValue(for: "top_k_logits")?.multiArrayValue,
            ids.count == logits.count
        else { return [] }
        let read = 0..<min(ids.count, alternativesRead)
        return alternatives(
            ids: read.map { ids[$0].intValue }, logits: read.map { logits[$0].floatValue },
            emitted: Int(token), prob: prob, blank: Int(blank))
    }

    // ADR 0002 D193
    static func alternatives(
        ids: [Int], logits: [Float], emitted: Int, prob: Float, blank: Int
    ) -> [(token: Int, prob: Float)] {
        guard let top = ids.firstIndex(of: emitted) else { return [] }
        var kept: [(token: Int, prob: Float)] = []
        for (id, logit) in zip(ids, logits) where id != emitted && id != blank {
            let score = prob * exp(logit - logits[top])
            guard score >= alternativeFloor else { break }
            kept.append((id, score))
        }
        return kept
    }

    /// What the prediction network makes of `state`; its `h` and `c` are the state once the token
    /// the joint picks next is taken.
    private func runDecoder(
        from state: Snapshot
    ) throws -> (output: MLMultiArray, h: MLMultiArray, c: MLMultiArray) {
        let targets = try MLMultiArray(shape: [1, 1], dataType: .int32)
        targets[0] = NSNumber(value: state.token)
        let targetLength = try MLMultiArray(shape: [1], dataType: .int32)
        targetLength[0] = 1
        let output = try decoderModel.prediction(
            from: MLDictionaryFeatureProvider(dictionary: [
                "targets": MLFeatureValue(multiArray: targets),
                "target_length": MLFeatureValue(multiArray: targetLength),
                "h_in": MLFeatureValue(multiArray: state.h),
                "c_in": MLFeatureValue(multiArray: state.c),
            ]))
        return try (output.array("decoder"), output.array("h_out"), output.array("c_out"))
    }

    private static func step(of encoded: MLMultiArray, at frame: Int) throws -> MLMultiArray {
        let size = encoded.shape[1].intValue
        let step = try MLMultiArray(shape: [1, NSNumber(value: size), 1], dataType: .float32)
        let source = encoded.dataPointer.bindMemory(to: Float.self, capacity: encoded.count)
        let target = step.dataPointer.bindMemory(to: Float.self, capacity: size)
        let sizeStride = encoded.strides[1].intValue
        let frameStride = encoded.strides[2].intValue
        for index in 0..<size {
            target[index] = source[index * sizeStride + frame * frameStride]
        }
        return step
    }
}

extension MLFeatureProvider {
    /// The array a model gave as `name`, which every export of the model has.
    func array(_ name: String) throws -> MLMultiArray {
        guard let array = featureValue(for: name)?.multiArrayValue else {
            throw ASRError.processingFailed("Unified model gave no \(name)")
        }
        return array
    }
}
