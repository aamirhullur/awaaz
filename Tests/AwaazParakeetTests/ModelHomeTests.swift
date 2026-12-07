import AwaazTestSupport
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

    // ADR 0014 D105
    @Test(arguments: [
        nil, "Encoder.mlmodelc/weights.bin\t7\nvocab.json\t2",
        "/Encoder.mlmodelc/weights.bin\t7\t0011223344556677\n/vocab.json\t2\t8899aabbccddeeff",
    ])
    func aCopyAnEarlierBuildSettledIsKeptAndItsMarkerRemoved(marker: String?) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["Encoder.mlmodelc/weights.bin": "weights", "vocab.json": "{}"])
        try FileManager.default.createDirectory(
            at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: bundled, to: home)
        let markerFile = home.appendingPathExtension("fingerprint")
        try marker?.write(to: markerFile, atomically: true, encoding: .utf8)
        let weights = home.appending(path: "Encoder.mlmodelc/weights.bin")
        let before = try identity(of: weights)
        #expect(ModelHome.settle(bundled, into: home) == home)
        #expect(try identity(of: weights) == before)
        #expect(!FileManager.default.fileExists(atPath: markerFile.path(percentEncoded: false)))
    }

    // ADR 0014 D105
    @Test func anOrdinaryLaunchReadsNoModelBytes() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["Encoder.mlmodelc/weights.bin": "weights"])
        try #require(ModelHome.settle(bundled, into: home) == home)
        for folder in [bundled, home] {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0],
                ofItemAtPath: folder.appending(path: "Encoder.mlmodelc/weights.bin")
                    .path(percentEncoded: false))
        }
        #expect(ModelHome.settle(bundled, into: home) == home)
    }

    // ADR 0014 D28
    @Test func aSettleWaitsWhileAnotherProcessStagesAndKeepsWhatItPublished() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["vocab.json": "{}"])
        try manager.createDirectory(
            at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        let other = open(
            home.appendingPathExtension("lock").path(percentEncoded: false),
            O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        try #require(other >= 0)
        defer { close(other) }
        try #require(flock(other, LOCK_EX) == 0)
        let staging = home.appendingPathExtension("partial-99999")
        try manager.copyItem(at: bundled, to: staging)
        let (events, sink) = AsyncStream.makeStream(of: String.self)
        DispatchQueue.global().async {
            let settled = ModelHome.settle(
                bundled, into: home, whileWaiting: { sink.yield("waiting") })
            sink.yield(settled == home ? "settled" : "in place")
            sink.finish()
        }
        var heard = events.makeAsyncIterator()
        #expect(await heard.next() == "waiting")
        #expect(manager.fileExists(atPath: staging.path(percentEncoded: false)))
        try manager.moveItem(at: staging, to: home)
        let published = try identity(of: home.appending(path: "vocab.json"))
        try #require(flock(other, LOCK_UN) == 0)
        #expect(await heard.next() == "settled")
        #expect(try identity(of: home.appending(path: "vocab.json")) == published)
    }

    // ADR 0012 D65
    @Test func aSettleWaitingForAnotherProcessHoldsNoPoolThread() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["vocab.json": "{}"])
        try FileManager.default.createDirectory(
            at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        let other = open(
            home.appendingPathExtension("lock").path(percentEncoded: false),
            O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        try #require(other >= 0)
        defer { close(other) }
        try #require(flock(other, LOCK_EX) == 0)
        let waitedOnPool = Mutex<Bool?>(nil)
        let settling = Task.detached {
            await ModelHome.settled(
                bundled, into: home, whileWaiting: { waitedOnPool.withLock { $0 = onSwiftPool } })
        }
        #expect(await eventually { waitedOnPool.withLock { $0 } != nil })
        try #require(flock(other, LOCK_UN) == 0)
        #expect(await settling.value == home)
        #expect(waitedOnPool.withLock { $0 } == false, "the lock wait held a Swift pool thread")
    }

    // ADR 0014 D108
    @Test(arguments: [ENOTSUP, EOPNOTSUPP])
    func aVolumeThatCannotLockStillSettles(error: Int32) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["vocab.json": "{}"])
        let settled = ModelHome.settle(
            bundled, into: home,
            locking: { _, _ in
                errno = error
                return -1
            })
        #expect(settled == home)
        #expect(
            FileManager.default.fileExists(
                atPath: home.appending(path: "vocab.json").path(percentEncoded: false)))
    }

    // ADR 0014 D108
    @Test func anotherLockErrorLoadsInPlace() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["vocab.json": "{}"])
        let settled = ModelHome.settle(
            bundled, into: home,
            locking: { _, _ in
                errno = ENOLCK
                return -1
            })
        #expect(settled == bundled)
    }

    static let temporaryVolumeIgnoresCase =
        (try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [
            .volumeSupportsCaseSensitiveNamesKey
        ]).volumeSupportsCaseSensitiveNames) == false

    // ADR 0014 D106
    @Test(.enabled(if: temporaryVolumeIgnoresCase))
    func aBundleURLInAnotherCaseSettlesUnderTheShippedName() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let shipped = try bundle(["vocab.json": "{}"])
        let spelled = shipped.deletingLastPathComponent().appending(path: "MODEL")
        let homes = root.appending(path: "home")
        let home = homes.appending(path: "model")
        func settle() -> URL? {
            ModelHome.home(for: spelled, in: homes).map { ModelHome.settle(spelled, into: $0) }
        }
        #expect(settle() == home)
        let before = try identity(of: home.appending(path: "vocab.json"))
        #expect(settle() == home)
        #expect(try identity(of: home.appending(path: "vocab.json")) == before)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: homes.path(percentEncoded: false))
                .sorted() == ["model", "model.lock", "model.record"])
    }

    // ADR 0014 D106
    @Test(.enabled(if: temporaryVolumeIgnoresCase))
    func aCopyAnEarlierBuildSettledInAnotherCaseIsKept() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = try bundle(["Encoder.mlmodelc/weights.bin": "weights", "vocab.json": "{}"])
        let homes = root.appending(path: "home")
        let legacy = homes.appending(path: "MODEL")
        try FileManager.default.createDirectory(at: homes, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: bundled, to: legacy)
        try "an earlier build's marker".write(
            to: legacy.appendingPathExtension("fingerprint"), atomically: true, encoding: .utf8)
        let weights = legacy.appending(path: "Encoder.mlmodelc/weights.bin")
        let before = try identity(of: weights)
        let home = try #require(ModelHome.home(for: bundled, in: homes))
        #expect(ModelHome.settle(bundled, into: home) == home)
        #expect(try identity(of: weights) == before)
    }

    // ADR 0014 D34
    @Test func aFileMovedWithItsBytesUnchangedMovesInTheSettledCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        _ = ModelHome.settle(try bundle(["Encoder.mlmodelc/weights.bin": "weights"]), into: home)
        _ = ModelHome.settle(try bundle(["Decoder.mlmodelc/weights.bin": "weights"]), into: home)
        func exists(_ path: String) -> Bool {
            FileManager.default.fileExists(
                atPath: home.appending(path: path).path(percentEncoded: false))
        }
        #expect(exists("Decoder.mlmodelc/weights.bin"))
        #expect(!exists("Encoder.mlmodelc/weights.bin"))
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
    @Test func aChangedByteAnywhereReplacesTheSettledCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let original = String(repeating: "w", count: 192 * 1024)
        let changed = String(original.prefix(65_536)) + "x" + String(original.dropFirst(65_537))
        _ = ModelHome.settle(try bundle(["Encoder.mlmodelc/weights.bin": original]), into: home)
        _ = ModelHome.settle(try bundle(["Encoder.mlmodelc/weights.bin": changed]), into: home)
        let text = try String(
            contentsOf: home.appending(path: "Encoder.mlmodelc/weights.bin"), encoding: .utf8)
        #expect(text == changed)
    }

    // ADR 0014 D41
    @Test(arguments: [ModelHome.pieceBytes - 1, ModelHome.pieceBytes + 100])
    func aChangedByteDeepInABigFileReplacesTheSettledCopy(offset: Int) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home").appending(path: "model")
        let original = String(repeating: "w", count: ModelHome.pieceBytes + 4096)
        let changed = String(original.prefix(offset) + "x" + original.dropFirst(offset + 1))
        _ = ModelHome.settle(try bundle(["Encoder.mlmodelc/weights.bin": original]), into: home)
        _ = ModelHome.settle(try bundle(["Encoder.mlmodelc/weights.bin": changed]), into: home)
        let settled = try Data(contentsOf: home.appending(path: "Encoder.mlmodelc/weights.bin"))
        #expect(settled.count == ModelHome.pieceBytes + 4096)
        #expect(settled[offset] == UInt8(ascii: "x"))
    }

    enum Side: CaseIterable {
        case bundle, settledCopy
    }

    struct Weights {
        let settled: String
        let bundled: String
    }

    private func weights(changing side: Side, by change: (URL) throws -> Void) throws -> Weights {
        let home = root.appending(path: "home").appending(path: "model")
        let bundled = try bundle(["Encoder.mlmodelc/weights.bin": "weights"])
        try #require(ModelHome.settle(bundled, into: home) == home)
        try change(
            (side == .bundle ? bundled : home).appending(path: "Encoder.mlmodelc/weights.bin"))
        try #require(ModelHome.settle(bundled, into: home) == home)
        func text(_ folder: URL) throws -> String {
            try String(
                contentsOf: folder.appending(path: "Encoder.mlmodelc/weights.bin"), encoding: .utf8)
        }
        return Weights(settled: try text(home), bundled: try text(bundled))
    }

    // ADR 0014 D105
    @Test(arguments: Side.allCases)
    func aSameSizeWriteInPlaceIsCaught(side: Side) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let after = try weights(changing: side) { file in
            let before = try identity(of: file)
            let handle = try FileHandle(forUpdating: file)
            try handle.seek(toOffset: 3)
            try handle.write(contentsOf: Data("x".utf8))
            try handle.close()
            try #require(try identity(of: file) == before)
        }
        #expect(after.settled == after.bundled)
    }

    // ADR 0014 D105
    @Test(arguments: Side.allCases)
    func aFileReplacedWithTheSameSizeAndTimeIsCaught(side: Side) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let after = try weights(changing: side) { file in
            let path = file.path(percentEncoded: false)
            var old = stat()
            try #require(stat(path, &old) == 0)
            try FileManager.default.removeItem(at: file)
            try Data("weighty".utf8).write(to: file)
            var times = [old.st_atimespec, old.st_mtimespec]
            try #require(utimensat(AT_FDCWD, path, &times, 0) == 0)
            var new = stat()
            try #require(stat(path, &new) == 0)
            try #require(new.st_ino != old.st_ino)
            try #require(new.st_size == old.st_size)
            try #require(
                new.st_mtimespec.tv_sec == old.st_mtimespec.tv_sec
                    && new.st_mtimespec.tv_nsec == old.st_mtimespec.tv_nsec)
        }
        #expect(after.settled == after.bundled)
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
