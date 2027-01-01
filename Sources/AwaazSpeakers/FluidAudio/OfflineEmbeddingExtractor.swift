// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Extraction/OfflineEmbeddingExtractor.swift,
// Sources/FluidAudio/Diarizer/Offline/Extraction/PLDATransform.swift,
// Sources/FluidAudio/Diarizer/Offline/Extraction/WeightInterpolation.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import CoreML

enum OfflineEmbeddingExtractor {
    /// The voices of each window whose speakers talk alone for a fifth of it or more. Each model
    /// takes at most 32 inputs at once, and the feed never has that many voices ready.
    static func voices(
        in windows: [[Float]], masks: [[UInt8]], models: OfflineDiarizerModels
    ) throws -> [[WindowAnalysis.Voice]] {
        let audioShape = try shape(of: "audio", in: models.fbankModel)
        let weightShape = try shape(of: "weights", in: models.embeddingModel)
        let features = try outputs(
            "fbank_features", of: models.fbankModel,
            from: windows.map { window in
                try ["audio": MLMultiArray.aligned(window, shape: audioShape)]
            })
        var found: [(window: Int, speaker: Int, embedding: [Float])] = []
        for (window, mask) in masks.enumerated() {
            SilenceAwareFbank.recenter(features[window], audio: windows[window])
            for speaker in 0..<WindowAnalysis.speakers {
                let bit = UInt8(1) << speaker
                let alone = mask.map { $0 == bit ? Float(1) : 0 }
                guard alone.reduce(0, +) >= Float(mask.count) * 0.2 else { continue }
                try Task.checkCancellation()
                let weights = try MLMultiArray.aligned(
                    resampled(alone, to: weightShape.last ?? alone.count), shape: weightShape)
                let embedding = try outputs(
                    "embedding", of: models.embeddingModel,
                    from: [["fbank_features": features[window], "weights": weights]])
                found.append((window, speaker, embedding[0].floats))
            }
        }
        var voices = masks.map { _ in [WindowAnalysis.Voice]() }
        guard !found.isEmpty else { return voices }
        let embeddings = try MLMultiArray.aligned(
            found.flatMap(\.embedding), shape: [found.count, 256])
        // Never Core ML's async prediction. ADR 0016 D27
        let rho = try models.pldaRhoModel.predictionNow(
            from: MLDictionaryFeatureProvider(["embeddings": embeddings]),
            options: MLPredictionOptions()
        ).array("rho").floats
        let dimension = VBxClustering.dimension
        for (place, voice) in found.enumerated() {
            voices[voice.window].append(
                WindowAnalysis.Voice(
                    speaker: voice.speaker, embedding: voice.embedding,
                    rho: rho[place * dimension..<(place + 1) * dimension].map { Double($0) }))
        }
        return voices
    }

    private static func shape(of input: String, in model: MLModel) throws -> [Int] {
        guard
            let constraint = model.modelDescription.inputDescriptionsByName[input]?
                .multiArrayConstraint
        else { throw OfflineDiarizationError.processingFailed("the model takes no \(input)") }
        let shape = constraint.shapeConstraint.enumeratedShapes.first ?? constraint.shape
        return shape.map(\.intValue)
    }

    /// `mask` stretched to `count` frames as `scipy.ndimage.zoom` does, straight between frames.
    static func resampled(_ mask: [Float], to count: Int) -> [Float] {
        guard mask.count != count else { return mask }
        let scale = Float(count) / Float(mask.count)
        return (0..<count).map { index -> Float in
            let place = min(max((Float(index) + 0.5) / scale - 0.5, 0), Float(mask.count - 1))
            let left = Int(place)
            let share = place - Float(left)
            return mask[left] * (1 - share) + mask[min(left + 1, mask.count - 1)] * share
        }
    }

    private static func outputs(
        _ name: String, of model: MLModel, from inputs: [[String: MLMultiArray]]
    ) throws -> [MLMultiArray] {
        let batch = MLArrayBatchProvider(
            array: try inputs.map { try MLDictionaryFeatureProvider($0) })
        let results = try model.predictions(from: batch, options: MLPredictionOptions())
        guard results.count == inputs.count else {
            throw OfflineDiarizationError.processingFailed(
                "\(results.count) outputs for \(inputs.count) inputs")
        }
        return try (0..<results.count).map { try results.features(at: $0).array(name) }
    }
}
