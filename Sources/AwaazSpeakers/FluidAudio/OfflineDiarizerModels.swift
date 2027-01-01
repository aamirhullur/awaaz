// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Core/OfflineDiarizerModels.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

@preconcurrency import CoreML
import Foundation
import OSLog

struct OfflineDiarizerModels: Sendable {
    let segmentationModel: MLModel
    let fbankModel: MLModel
    let embeddingModel: MLModel
    let pldaRhoModel: MLModel
    let pldaPsi: [Double]

    private struct Parameters: Decodable {
        struct Tensors: Decodable { let psi: Tensor }
        struct Tensor: Decodable { let data_base64: String }
        let tensors: Tensors
    }

    /// Loads the four compiled models and the PLDA parameters from one folder. ADR 0016 D9
    static func load(from directory: URL) throws -> OfflineDiarizerModels {
        func model(_ name: String, _ computeUnits: MLComputeUnits) throws -> MLModel {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = computeUnits
            let url = directory.appendingPathComponent(name + ".mlmodelc", isDirectory: true)
            do {
                return try MLModel(contentsOf: url, configuration: configuration)
            } catch {
                throw OfflineDiarizationError.modelNotLoaded(name)
            }
        }
        return OfflineDiarizerModels(
            segmentationModel: try model("Segmentation", .cpuAndNeuralEngine),
            fbankModel: try model("FBank", .cpuOnly),
            embeddingModel: try model("Embedding", .cpuAndNeuralEngine),
            pldaRhoModel: try model("PldaRho", .cpuAndNeuralEngine),
            pldaPsi: try psi(from: directory))
    }

    private static func psi(from directory: URL) throws -> [Double] {
        let file = directory.appendingPathComponent("plda-parameters.json", isDirectory: false)
        let parameters = try JSONDecoder().decode(Parameters.self, from: Data(contentsOf: file))
        guard
            let data = Data(
                base64Encoded: parameters.tensors.psi.data_base64,
                options: .ignoreUnknownCharacters),
            data.count >= MemoryLayout<Float>.stride
        else {
            throw OfflineDiarizationError.processingFailed("cannot read the PLDA psi parameters")
        }
        let count = data.count / MemoryLayout<Float>.stride
        guard count == VBxClustering.dimension else {
            Log.speakers.warning("\(count) PLDA psi values do not fit; every one is taken as 1")
            return [Double](repeating: 1, count: VBxClustering.dimension)
        }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            bytes.bindMemory(to: Float.self).map { Double($0) }
        }
    }
}
