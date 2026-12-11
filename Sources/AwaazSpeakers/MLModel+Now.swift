@preconcurrency import CoreML

extension MLModel {
    // ADR 0016 D27
    nonisolated func predictionNow(
        from input: any MLFeatureProvider, options: MLPredictionOptions
    ) throws -> any MLFeatureProvider {
        try prediction(from: input, options: options)
    }
}
