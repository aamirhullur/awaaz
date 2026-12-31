// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Extraction/OfflineEmbeddingExtractor.swift,
// Sources/FluidAudio/Diarizer/Offline/Extraction/PLDATransform.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import CoreML

enum OfflineEmbeddingExtractor {
    /// The voices of each window whose speakers talk alone for a fifth of it or more. Each model
    /// takes at most 32 inputs at once, and the feed never has that many voices ready.
    static func voices(
        in windows: [[Float]], masks: [[UInt8]], models: OfflineDiarizerModels
    ) throws -> [[WindowAnalysis.Voice]] {
        let features = try outputs(
            "fbank_features", of: models.fbankModel,
            from: windows.map { window in
                try ["audio": MLMultiArray.aligned(window, shape: [1, 1, window.count])]
            })
        var found: [(window: Int, speaker: Int, embedding: [Float])] = []
        for (window, mask) in masks.enumerated() {
            SilenceAwareFbank.recenter(features[window], audio: windows[window])
            for speaker in 0..<WindowAnalysis.speakers {
                let bit = UInt8(1) << speaker
                let alone = mask.map { $0 == bit ? Float(1) : 0 }
                guard alone.reduce(0, +) >= Float(mask.count) * 0.2 else { continue }
                try Task.checkCancellation()
                let weights = try MLMultiArray.aligned(alone, shape: [1, mask.count])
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

    private static func outputs(
        _ name: String, of model: MLModel, from inputs: [[String: MLMultiArray]]
    ) throws -> [MLMultiArray] {
        let batch = MLArrayBatchProvider(
            array: try inputs.map { try MLDictionaryFeatureProvider($0) })
        let results = try model.predictions(from: batch, options: MLPredictionOptions())
        return try (0..<results.count).map { try results.features(at: $0).array(name) }
    }
}
