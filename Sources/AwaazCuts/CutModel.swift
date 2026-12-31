@preconcurrency import CoreML
import Foundation
import os

// ADR 0019 D8
protocol CutScoring: Sendable {
    func pCut(_ ids: [Int32]) throws -> [Float]
}

struct CutRuntime: Decodable {
    let threshold: Float
    let maxTokens: Int
}

// ADR 0019 D8
struct CutModel: CutScoring {
    static let packageName = "Tagger.mlpackage"
    static let compiledName = "Tagger.mlmodelc"

    struct UnreadableOutput: Error {}

    private let model: MLModel

    init(in directory: URL) throws {
        model = try Self.load(from: directory)
    }

    private static func load(from directory: URL) throws -> MLModel {
        let configuration = MLModelConfiguration()
        // ADR 0019 D8
        configuration.computeUnits = .cpuOnly
        do {
            return try MLModel(contentsOf: compiled(in: directory), configuration: configuration)
        } catch {
            Log.cuts.notice("the compiled cut model did not load, compiling it again: \(error)")
            try? FileManager.default.removeItem(at: directory.appending(path: compiledName))
            return try MLModel(contentsOf: compiled(in: directory), configuration: configuration)
        }
    }

    private static func compiled(in directory: URL) throws -> URL {
        let manager = FileManager.default
        let kept = directory.appending(path: compiledName, directoryHint: .isDirectory)
        if manager.fileExists(atPath: kept.path(percentEncoded: false)) { return kept }
        let fresh = try MLModel.compileModel(at: directory.appending(path: packageName))
        do {
            try manager.moveItem(at: fresh, to: kept)
            return kept
        } catch {
            Log.cuts.notice("the compiled cut model could not be kept: \(error)")
            return fresh
        }
    }

    func pCut(_ ids: [Int32]) throws -> [Float] {
        let shape = [1, NSNumber(value: ids.count)]
        let input = try MLMultiArray(shape: shape, dataType: .int32)
        let mask = try MLMultiArray(shape: shape, dataType: .int32)
        for (position, id) in ids.enumerated() {
            input[[0, NSNumber(value: position)]] = NSNumber(value: id)
            mask[[0, NSNumber(value: position)]] = 1
        }
        let output = try model.prediction(
            from: MLDictionaryFeatureProvider(dictionary: [
                "input_ids": MLFeatureValue(multiArray: input),
                "attention_mask": MLFeatureValue(multiArray: mask),
            ]))
        guard let scores = output.featureValue(for: "p_cut")?.multiArrayValue,
            scores.count == ids.count
        else { throw UnreadableOutput() }
        return ids.indices.map { scores[[0, NSNumber(value: $0)]].floatValue }
    }
}

enum Log {
    // ADR 0012 D29
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let cuts = Logger(subsystem: subsystem, category: "cuts")
}
