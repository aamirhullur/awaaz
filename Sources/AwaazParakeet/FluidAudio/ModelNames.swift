// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ModelNames.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import Foundation

// Awaaz: the Parakeet Unified names alone, without the download sets of `requiredModels`.
enum ModelNames {
    public enum ParakeetUnified {
        // Mel features are computed natively in Swift (`UnifiedMelExtractor` /
        // `AudioMelSpectrogram` + NeMo per_feature normalization), so the CoreML
        // preprocessor bundle is neither downloaded nor loaded.
        /// Encoders ship in two precisions. int8 (per-channel linear symmetric
        /// weights) is the default: identical test-clean WER to fp16
        /// (1.83%/2.14% vs 1.82%/2.15%), same ANE latency, half the download.
        public static let streamingEncoderInt8File =
            "parakeet_unified_encoder_streaming_70_13_13_int8.mlmodelc"
        public static let streamingEncoderFp16File =
            "parakeet_unified_encoder_streaming_70_13_13.mlmodelc"
        public static let offlineEncoderInt8File = "parakeet_unified_encoder_int8.mlmodelc"
        public static let offlineEncoderFp16File = "parakeet_unified_encoder.mlmodelc"
        public static let decoderFile = "parakeet_unified_decoder.mlmodelc"
        public static let jointDecisionFile = "parakeet_unified_joint_decision_single_step.mlmodelc"
        public static let vocab = "vocab.json"
        public static let metadata = "metadata.json"

        /// Streaming encoder bundle name. The `[left, chunk, right]` attention
        /// context is baked into the encoder at conversion time and encoded in
        /// the filename suffix (e.g. `70_13_13`), so each latency tier is a
        /// distinct file. Defaults to the shipped `70_13_13` (2.08 s) config.
        public static func streamingEncoderFile(
            precision: UnifiedEncoderPrecision, contextSuffix: String = "70_13_13"
        ) -> String {
            let base = "parakeet_unified_encoder_streaming_\(contextSuffix)"
            return precision == .int8 ? "\(base)_int8.mlmodelc" : "\(base).mlmodelc"
        }

        public static func offlineEncoderFile(precision: UnifiedEncoderPrecision) -> String {
            precision == .int8 ? offlineEncoderInt8File : offlineEncoderFp16File
        }
    }
}
