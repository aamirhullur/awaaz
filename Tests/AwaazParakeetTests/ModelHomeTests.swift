import Foundation
import Testing

@testable import AwaazParakeet

@Suite struct ModelHomeTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "awaaz-model-home-\(UUID().uuidString)")

    private func bundle(_ files: [String: String]) throws -> URL {
        let bundled = root.appending(path: "bundle").appending(path: "model")
        try? FileManager.default.removeItem(at: bundled)
        for (name, text) in files {
            let file = bundled.appending(path: name)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        return bundled
    }

    private func identity(of file: URL) throws -> Int {
        try #require(
            try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[
                .systemFileNumber] as? Int)
    }

    /// The point of the home: a rebuild that copies the same models leaves the settled files
    /// untouched, so CoreML's compiled programs for them still apply.
    @Test func aRebuildWithTheSameModelsLeavesTheSettledFilesAlone() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let first = ModelHome.settle(
            try bundle(["Encoder.mlmodelc/weights.bin": "weights", "vocab.json": "{}"]), into: home)
        #expect(first == home)
        let before = try identity(of: home.appending(path: "Encoder.mlmodelc/weights.bin"))
        let again = ModelHome.settle(
            try bundle(["Encoder.mlmodelc/weights.bin": "weights", "vocab.json": "{}"]), into: home)
        #expect(again == home)
        #expect(try identity(of: home.appending(path: "Encoder.mlmodelc/weights.bin")) == before)
    }

    @Test func changedModelsReplaceTheSettledCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        _ = ModelHome.settle(try bundle(["vocab.json": "{}"]), into: home)
        _ = ModelHome.settle(try bundle(["vocab.json": "{\"a\": 1}"]), into: home)
        let text = try String(contentsOf: home.appending(path: "vocab.json"), encoding: .utf8)
        #expect(text == "{\"a\": 1}")
    }

    /// A model converted again to the same size, as a requantized encoder is, must replace the
    /// settled copy too: a size alone let it through, and the app loaded the old weights.
    @Test func changedBytesOfTheSameSizeReplaceTheSettledCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        _ = ModelHome.settle(try bundle(["vocab.json": "{\"a\": 1}"]), into: home)
        _ = ModelHome.settle(try bundle(["vocab.json": "{\"a\": 2}"]), into: home)
        let text = try String(contentsOf: home.appending(path: "vocab.json"), encoding: .utf8)
        #expect(text == "{\"a\": 2}")
    }

    /// The bytes sampled are the first and last 64 KB: a change in the middle of a big weights
    /// file is not seen, by design, and a change at either end is.
    @Test func theFingerprintSamplesBothEndsOfABigFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let big = String(repeating: "w", count: ModelHome.sampleBytes * 3)
        let first = try ModelHome.fingerprint(of: try bundle(["weights.bin": big]))
        let tailChanged = try ModelHome.fingerprint(
            of: try bundle(["weights.bin": String(big.dropLast()) + "x"]))
        let headChanged = try ModelHome.fingerprint(
            of: try bundle(["weights.bin": "x" + String(big.dropFirst())]))
        #expect(first != tailChanged)
        #expect(first != headChanged)
        #expect(first == (try ModelHome.fingerprint(of: try bundle(["weights.bin": big]))))
    }

    /// A process that died mid-settle leaves a staging folder behind; the next settle clears it
    /// and still lands the models.
    @Test func aStaleStagingFolderIsClearedAndTheModelsStillSettle() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let stale = home.appendingPathExtension("partial-99999")
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        let settled = ModelHome.settle(try bundle(["vocab.json": "{}"]), into: home)
        #expect(settled == home)
        #expect(!FileManager.default.fileExists(atPath: stale.path(percentEncoded: false)))
    }

    @Test func withoutAHomeTheBundledModelsLoadInPlace() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = try bundle(["vocab.json": "{}"])
        #expect(ModelHome.settle(bundled, into: nil) == bundled)
    }
}
