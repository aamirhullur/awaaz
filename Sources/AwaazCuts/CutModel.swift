@preconcurrency import CoreML
import Foundation
import os

// ADR 0019 D8
/// Scores a line of token ids: for each token, the probability its word should be cut.
protocol CutScoring: Sendable {
    func pCut(_ ids: [Int32]) throws -> [Float]
}

/// The model folder's settings, from its runtime.json.
struct CutRuntime: Decodable, Equatable {
    /// A word is cut when its first token's probability is at least this.
    let threshold: Float
    /// The most tokens one line may hold, `[CLS]` and `[SEP]` included.
    let maxTokens: Int
}

// ADR 0019 D8
/// The cut tagger's Core ML model on the CPU, with its tokenizer and settings.
struct CutModel: CutScoring {
    static let packageName = "Tagger.mlpackage"
    static let compiledName = "Tagger.mlmodelc"
    static let tokenizerName = "tokenizer.json"
    static let runtimeName = "runtime.json"

    enum ModelError: Error, Equatable {
        case output(String)
    }

    let model: MLModel

    /// Loads the model in `directory`, compiling it once and keeping the compiled copy beside it, then warms it up.
    static func load(from directory: URL) throws -> (CutModel, CutTokenizer, CutRuntime) {
        let runtime = try JSONDecoder().decode(
            CutRuntime.self, from: Data(contentsOf: directory.appending(path: runtimeName)))
        let tokenizer = try CutTokenizer(
            json: Data(contentsOf: directory.appending(path: tokenizerName)))
        let configuration = MLModelConfiguration()
        // ADR 0019 D8
        configuration.computeUnits = .cpuOnly
        let kept = directory.appending(path: compiledName, directoryHint: .isDirectory)
        let model: MLModel
        do {
            model = try MLModel(
                contentsOf: try compiled(in: directory), configuration: configuration)
        } catch {
            Log.cuts.notice("the compiled cut model did not load, compiling it again: \(error)")
            try? FileManager.default.removeItem(at: kept)
            model = try MLModel(
                contentsOf: try compiled(in: directory), configuration: configuration)
        }
        let loaded = CutModel(model: model)
        _ = try loaded.pCut(tokenizer.line(["Warm", "up."]).ids)
        return (loaded, tokenizer, runtime)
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
        let count = ids.count
        let shape = [1, NSNumber(value: count)]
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
            scores.count == count
        else { throw ModelError.output("p_cut is missing or not \(count) long") }
        return (0..<count).map { scores[[0, NSNumber(value: $0)]].floatValue }
    }
}

enum Log {
    // ADR 0012 D29
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.razah.awaaz"
    static let cuts = Logger(subsystem: subsystem, category: "cuts")
}
