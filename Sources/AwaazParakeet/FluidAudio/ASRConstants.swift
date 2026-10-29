// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Shared/ASRConstants.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import Foundation

/// Constants for ASR audio processing and frame calculations
enum ASRConstants {
    /// Audio sample rate expected by ASR models
    public static let sampleRate: Int = 16_000

    // Awaaz: the frame and word-boundary constants the seam collapse reads, without the
    // TDT limits and confidence bounds.
    /// Mel-spectrogram hop size in samples (10ms at 16kHz)
    public static let melHopSize: Int = 160

    /// Encoder subsampling factor (8x downsampling from mel frames to encoder frames)
    public static let encoderSubsampling: Int = 8

    /// Samples per encoder frame (melHopSize * encoderSubsampling)
    /// Each encoder frame represents ~80ms of audio at 16kHz
    public static let samplesPerEncoderFrame: Int = melHopSize * encoderSubsampling  // 1280

    /// Duration of one encoder frame in seconds (80ms)
    public static let secondsPerEncoderFrame: Double =
        Double(samplesPerEncoderFrame) / Double(sampleRate)  // 0.08

    /// SentencePiece word-boundary marker (U+2581 LOWER ONE EIGHTH BLOCK).
    /// Prefixes tokens that begin a new word in BPE/Unigram tokenization.
    /// Used by Parakeet's tokenizer (TDT vocab, CTC vocab, etc.) and the
    /// rescorer's word-boundary detection.
    public static let sentencePieceWordBoundary: String = "▁"
}
