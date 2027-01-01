// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedConfig.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: only the streaming
// window varies here, the rest is the shipped model's and constant.

/// The streaming window of Parakeet Unified 0.6B in 80 ms encoder frames, its attention mask baked
/// into the encoder at conversion: 5.6 s of history, a 1.04 s chunk and 1.04 s of look-ahead here.
struct UnifiedConfig: Sendable {
    var leftFrames = 70
    var chunkFrames = 13
    var rightFrames = 13

    static let sampleRate = 16_000
    static let frameSamples = 1280
    static let secondsPerFrame = 0.08

    var windowSamples: Int { (leftFrames + chunkFrames + rightFrames) * Self.frameSamples }
    /// The window's part of a streaming encoder's name, such as "70_13_13".
    var contextSuffix: String { "\(leftFrames)_\(chunkFrames)_\(rightFrames)" }
}
