// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedStreamingWindower.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: without its reset.

/// Which samples each streaming encoder run hears and which of its frames are decoded, as NeMo's
/// `StreamingBatchedAudioBuffer` has it: the first run waits for a chunk and its look-ahead, each
/// later one for a chunk. A run hears the window ending at the samples consumed, and the frames of
/// its look-ahead are decoded by the next.
struct UnifiedStreamingWindower {
    let config: UnifiedConfig

    private(set) var consumedSamples = 0
    private var decodedFrames = 0
    private var isFlushed = false

    struct WindowPlan {
        /// The stream's samples to hear, a whole number of frames in.
        let samples: Range<Int>
        /// The look-ahead's frames, 0 on the last window.
        let holdbackFrames: Int

        var startFrame: Int { samples.lowerBound / UnifiedConfig.frameSamples }
    }

    init(config: UnifiedConfig) {
        self.config = config
    }

    /// The next window of a stream `totalSamples` long so far, nil when it has too little new
    /// audio. With `isFinal` the last window takes what is left, or hears the end once more to
    /// decode the look-ahead held back.
    mutating func nextWindow(totalSamples: Int, isFinal: Bool) -> WindowPlan? {
        guard !isFlushed else { return nil }
        let lookahead = consumedSamples == 0 ? config.rightFrames : 0
        let next =
            consumedSamples + (config.chunkFrames + lookahead) * UnifiedConfig.frameSamples
        guard next <= totalSamples || isFinal && totalSamples > 0 else { return nil }
        consumedSamples = min(next, totalSamples)
        isFlushed = isFinal && consumedSamples == totalSamples
        let frame = UnifiedConfig.frameSamples
        let start = max(0, consumedSamples - config.windowSamples)
        return WindowPlan(
            samples: ((start + frame - 1) / frame * frame)..<consumedSamples,
            holdbackFrames: isFlushed ? 0 : config.rightFrames)
    }

    /// The frames of `plan`'s run to decode, of the `encoderLength` it gave, nil when none is new.
    mutating func decodeRange(encoderLength: Int, plan: WindowPlan) -> Range<Int>? {
        let start = decodedFrames - plan.startFrame
        let end = encoderLength - plan.holdbackFrames
        guard end > start, start >= 0 else { return nil }
        decodedFrames += end - start
        return start..<end
    }
}
