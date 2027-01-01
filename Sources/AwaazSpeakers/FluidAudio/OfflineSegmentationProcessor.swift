// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Segmentation/OfflineSegmentationProcessor.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import CoreML

enum OfflineSegmentationProcessor {
    /// The speakers each class of the model stands for, a bit per speaker.
    private static let powerset: [UInt8] = [
        0b000, 0b001, 0b010, 0b100, 0b011, 0b101, 0b110, 0b111,
    ]

    /// Who speaks in each frame of each window. The model takes at most 32 windows at once, and the
    /// feed never has that many ready. ADR 0016 D3
    static func masks(of windows: [[Float]], by model: MLModel) throws -> [[UInt8]] {
        let audio = try MLMultiArray.aligned(
            Array(windows.joined()), shape: [windows.count, 1, windows[0].count])
        // Never Core ML's async prediction. ADR 0016 D27
        let result = try model.predictionNow(
            from: MLDictionaryFeatureProvider(["audio": audio]), options: MLPredictionOptions())
        let names = ["segments", "log_probs"] + Array(result.featureNames)
        let arrays = names.compactMap { result.featureValue(for: $0)?.multiArrayValue }
        guard let output = arrays.first, output.shape.count >= 2 else {
            throw OfflineDiarizationError.processingFailed(
                "no scores among \(result.featureNames)")
        }
        let shape = output.shape.map(\.intValue)
        let frames = shape[shape.count - 2]
        let classes = shape[shape.count - 1]
        let scores = output.floats
        guard scores.count >= windows.count * frames * classes else {
            throw OfflineDiarizationError.processingFailed(
                "scores of shape \(shape) for \(windows.count) windows")
        }
        return windows.indices.map { window in
            (0..<frames).map { frame in
                let first = (window * frames + frame) * classes
                var best = 0
                for place in 1..<classes where scores[first + place] > scores[first + best] {
                    best = place
                }
                return powerset[min(best, powerset.count - 1)]
            }
        }
    }
}
