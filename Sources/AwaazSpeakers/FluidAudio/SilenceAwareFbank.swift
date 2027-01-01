// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Extraction/SilenceAwareFbank.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import CoreML

/// Re-centers FBANK features on the frames that hold signal (#981).
///
/// The bundled `FBank.mlmodelc` ends with `features = mel - reduce_mean(mel, frames)`.
/// A frame of exact digital silence sits at the log floor, so in a window that is
/// mostly silence (a muted call track, end-of-file padding) that mean is dominated by
/// the floor and every speech frame is shifted by it: the window's embedding loses the
/// voice. Because the model only subtracts a per-band constant, subtracting the mean of
/// its output over the non-silent frames gives exactly the features of a model whose
/// mean excluded the silent frames. Windows without a silent frame are left untouched.
enum SilenceAwareFbank {
    /// Re-centers one `[1, 1, bands, frames]` output in place. A frame is 25 ms of `audio`, one
    /// every 10 ms, at 16 kHz.
    static func recenter(_ features: MLMultiArray, audio: [Float]) {
        guard features.dataType == .float32, features.shape.count == 4 else { return }
        let frames = 0..<features.shape[3].intValue
        let voiced = frames.filter { frame in
            audio.dropFirst(frame * 160).prefix(400).contains { $0 != 0 }
        }
        guard !voiced.isEmpty, voiced.count < frames.count else { return }
        let values = features.dataPointer.assumingMemoryBound(to: Float.self)
        let bandStride = features.strides[2].intValue
        let frameStride = features.strides[3].intValue
        for band in 0..<features.shape[2].intValue {
            let row = values + band * bandStride
            let mean =
                voiced.reduce(Float(0)) { $0 + row[$1 * frameStride] } / Float(voiced.count)
            for frame in frames { row[frame * frameStride] -= mean }
        }
    }
}
