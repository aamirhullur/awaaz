import Dispatch
import Foundation
import Synchronization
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

    // ADR 0014 D39
    @Test(arguments: [false, true])
    func aRebuildWithTheSameModelsLeavesTheSettledFilesAlone(bundleEndsInSlash: Bool) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        func bundled() throws -> URL {
            let folder = try bundle(["Encoder.mlmodelc/weights.bin": "weights", "vocab.json": "{}"])
            return URL(
                filePath: folder.path(percentEncoded: false),
                directoryHint: bundleEndsInSlash ? .isDirectory : .notDirectory)
        }
        let first = ModelHome.settle(try bundled(), into: home)
        #expect(first == home)
        let before = try identity(of: home.appending(path: "Encoder.mlmodelc/weights.bin"))
        let again = ModelHome.settle(try bundled(), into: home)
        #expect(again == home)
        #expect(try identity(of: home.appending(path: "Encoder.mlmodelc/weights.bin")) == before)
    }

    // ADR 0014 D104
    @Test func theFingerprintIsTheSameHoweverTheFolderIsSpelled() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let path = try bundle(["Encoder.mlmodelc/weights.bin": "weights"])
            .path(percentEncoded: false)
        #expect(
            try ModelHome.fingerprint(of: URL(filePath: path, directoryHint: .isDirectory))
                == ModelHome.fingerprint(of: URL(filePath: path, directoryHint: .notDirectory)))
    }

    @Test func changedModelsReplaceTheSettledCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        _ = ModelHome.settle(try bundle(["vocab.json": "{}"]), into: home)
        _ = ModelHome.settle(try bundle(["vocab.json": "{\"a\": 1}"]), into: home)
        let text = try String(contentsOf: home.appending(path: "vocab.json"), encoding: .utf8)
        #expect(text == "{\"a\": 1}")
    }

    @Test(arguments: [false, true])
    func aDamagedSettledModelIsReplaced(removeFile: Bool) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let contents = "intact"
        let bundled = try bundle(["plda-parameters.json": contents])
        try #require(ModelHome.settle(bundled, into: home) == home)
        let file = home.appending(path: "plda-parameters.json")
        if removeFile {
            try FileManager.default.removeItem(at: file)
        } else {
            try "broken".write(to: file, atomically: true, encoding: .utf8)
        }
        #expect(ModelHome.settle(bundled, into: home) == home)
        #expect(try String(contentsOf: file, encoding: .utf8) == contents)
    }

    @Test func concurrentSettlementsShareOneCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(
            Dictionary(uniqueKeysWithValues: (0..<48).map { ("\($0).bin", "weights") }))
        let attempts = 16
        let successful = Mutex(0)
        DispatchQueue.concurrentPerform(iterations: attempts) { _ in
            if ModelHome.settle(bundled, into: home) == home {
                successful.withLock { $0 += 1 }
            }
        }
        #expect(successful.withLock { $0 } == attempts)
    }

    // ADR 0014 D40
    @Test func changedBytesOfTheSameSizeReplaceTheSettledCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        _ = ModelHome.settle(try bundle(["vocab.json": "{\"a\": 1}"]), into: home)
        _ = ModelHome.settle(try bundle(["vocab.json": "{\"a\": 2}"]), into: home)
        let text = try String(contentsOf: home.appending(path: "vocab.json"), encoding: .utf8)
        #expect(text == "{\"a\": 2}")
    }

    // ADR 0014 D41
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

    // ADR 0014 D42
    @Test func aStaleStagingFolderIsClearedAndTheModelsStillSettle() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let stale = home.appendingPathExtension("partial-99999")
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        let settled = ModelHome.settle(try bundle(["vocab.json": "{}"]), into: home)
        #expect(settled == home)
        #expect(!FileManager.default.fileExists(atPath: stale.path(percentEncoded: false)))
    }

    // ADR 0014 D43
    @Test func aModelTheBundleNoLongerShipsIsRemoved() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        let homes = root.appending(path: "home")
        let retired = homes.appending(path: "old-engine-0.6b")
        let shipped = homes.appending(path: "other-engine-0.6b")
        for folder in [retired, shipped] {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: folder.appendingPathExtension("fingerprint"))
        }
        try manager.createDirectory(
            at: root.appending(path: "bundle").appending(path: "other-engine-0.6b"),
            withIntermediateDirectories: true)
        let home = homes.appending(path: "model")
        #expect(ModelHome.settle(try bundle(["vocab.json": "{}"]), into: home) == home)
        func exists(_ url: URL) -> Bool {
            manager.fileExists(atPath: url.path(percentEncoded: false))
        }
        #expect(!exists(retired))
        #expect(!exists(retired.appendingPathExtension("fingerprint")))
        #expect(exists(shipped))
        #expect(exists(shipped.appendingPathExtension("fingerprint")))
        #expect(exists(home))
    }

    @Test func withoutAHomeTheBundledModelsLoadInPlace() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = try bundle(["vocab.json": "{}"])
        #expect(ModelHome.settle(bundled, into: nil) == bundled)
    }
}
