// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedAsrManager.swift and
// Sources/FluidAudio/ModelNames.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: what the streaming and
// the whole-take engine share, with only the int8 encoders and no download.

@preconcurrency import CoreML
import Foundation

/// What runs an encoder over one window: the loaded model, or a fake in tests.
protocol WindowEncoding {
    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider
}

extension MLModel: WindowEncoding {}

/// What decodes a window's encoder frames: the loaded RNNT decoder, or a fake in tests.
protocol WindowDecoding: AnyObject {
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission]
    func snapshot() -> UnifiedRnntDecoder.Snapshot
    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot)
    func reset() throws
}

extension UnifiedRnntDecoder: WindowDecoding {}

/// The loaded models of one engine.
struct UnifiedModels {
    static let offlineEncoderFile = "parakeet_unified_encoder_int8.mlmodelc"

    let encoder: any WindowEncoding
    /// Nil only for a test of the windows an engine runs.
    let decoder: (any WindowDecoding)?
    let vocabulary: [Int: String]
    let mel: UnifiedMelExtractor

    /// Loads the encoder at `encoder`, or its function `function`, and the rest from `directory`.
    /// The encoder never runs on the GPU, where CoreML aborts on int8 weights; the decoder's tiny
    /// steps stay on the CPU.
    static func load(
        encoder: URL, function: String? = nil, windowSamples: Int, from directory: URL
    ) async throws -> UnifiedModels {
        let neural = MLModelConfiguration()
        neural.allowLowPrecisionAccumulationOnGPU = true
        neural.computeUnits = .cpuAndNeuralEngine
        neural.functionName = function
        let cpu = MLModelConfiguration()
        cpu.computeUnits = .cpuOnly
        return UnifiedModels(
            encoder: try await MLModel.load(contentsOf: encoder, configuration: neural),
            decoder: try UnifiedRnntDecoder(
                decoderModel: await MLModel.load(
                    contentsOf: directory.appendingPathComponent(
                        "parakeet_unified_decoder.mlmodelc"),
                    configuration: cpu),
                jointDecisionModel: await MLModel.load(
                    contentsOf: directory.appendingPathComponent(
                        "parakeet_unified_joint_decision_single_step.mlmodelc"),
                    configuration: cpu)),
            vocabulary: try Tokenizer.vocabulary(at: directory.appending(path: "vocab.json")),
            mel: UnifiedMelExtractor(windowSamples: windowSamples))
    }

    /// Runs the encoder over `samples`, padded to its window, and says how many frames it heard.
    func encode(_ samples: [Float]) async throws -> (encoded: MLMultiArray, frames: Int) {
        let (mel, length) = try self.mel.features(of: samples)
        let output = try await encoder.prediction(
            from: MLDictionaryFeatureProvider(dictionary: [
                "mel": MLFeatureValue(multiArray: mel),
                "mel_length": MLFeatureValue(multiArray: length),
            ]))
        let encoded = try output.array("encoder")
        let frames = try output.array("encoder_length")[0].intValue
        return (encoded, min(frames, encoded.shape[2].intValue))
    }
}
