import CryptoKit
import Foundation
import Testing

@testable import AwaazParakeet

@Suite struct ModelDownloaderTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "awaaz-model-download-\(UUID().uuidString)")

    var folder: URL { root.appending(path: "models") }

    /// A small model packed as script/package-model.sh packs one, and its pin.
    private func packed() async throws -> (archive: ModelArchive, bytes: Data) {
        let model = root.appending(path: "source/model")
        let weights = model.appending(path: "Encoder.mlmodelc/weights.bin")
        try FileManager.default.createDirectory(
            at: weights.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Random, so the archive is as large as the weights and arrives in many pieces.
        var noise = Data(count: 256 * 1024)
        noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try noise.write(to: weights)
        try Data("{}".utf8).write(to: model.appending(path: "vocab.json"))
        let file = root.appending(path: "source/model.aar")
        let aa = Process()
        aa.executableURL = URL(filePath: "/usr/bin/aa")
        aa.arguments = [
            "archive", "-d", model.path(percentEncoded: false), "-o",
            file.path(percentEncoded: false),
        ]
        // Waited for without blocking a thread: tests beside this one time real work.
        let status = try await withCheckedThrowingContinuation { continuation in
            aa.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try aa.run() } catch { continuation.resume(throwing: error) }
        }
        try #require(status == 0)
        let bytes = try Data(contentsOf: file)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let archive = ModelArchive(
            name: "test-model", fileName: "test-model.aar", sha256: digest,
            byteCount: Int64(bytes.count), url: URL(string: "https://example.invalid/m.aar")!)
        return (archive, bytes)
    }

    private func downloader(_ archive: ModelArchive, from source: URL) -> ModelDownloader {
        ModelDownloader(
            archive: archive, source: source, folder: folder,
            configuration: FakeServer.configuration, resumeDelay: .zero)
    }

    /// Runs a download to its end and returns every state it passed through.
    private func states(of downloader: ModelDownloader) async -> [ModelDownloader.State] {
        let updates = await downloader.updates()
        await downloader.start()
        await downloader.finished()
        var seen: [ModelDownloader.State] = []
        // The first is the state before the start, which may be the last run's failure.
        for await state in updates.dropFirst() {
            seen.append(state)
            if case .ready = state { break }
            if case .failed = state { break }
        }
        return seen
    }

    private func damaged(_ bytes: Data) -> Data {
        var copy = bytes
        copy[copy.count / 2] ^= 0xFF
        return copy
    }

    @Test func progressRisesToReadyAndTheModelUnpacks() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { request, _ in .serving(bytes, to: request) }
        let seen = await states(of: downloader(archive, from: source))
        let fractions = seen.compactMap { state -> Double? in
            if case .downloading(let fraction) = state { return fraction }
            return nil
        }
        #expect(fractions == fractions.sorted())
        #expect(fractions.contains { $0 > 0 && $0 < 1 })
        #expect(fractions.last == 1)
        let installed = try #require(ModelDownloader.installed(archive, in: folder))
        #expect(seen.suffix(3) == [.verifying, .unpacking, .ready(installed)])
        #expect(installed.lastPathComponent == archive.folderName)
        #expect(
            FileManager.default.fileExists(
                atPath: installed.appending(path: "Encoder.mlmodelc/weights.bin").path(
                    percentEncoded: false)))
        #expect(
            !FileManager.default.fileExists(
                atPath: folder.appending(path: archive.partName).path(percentEncoded: false)))
    }

    @Test func aDroppedConnectionResumesWhereItStopped() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let half = bytes.count / 2
        let source = FakeServer.serve { request, index in
            guard index == 0 else { return .serving(bytes, to: request) }
            return FakeServer.Reply(body: bytes.prefix(half), failure: .networkConnectionLost)
        }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        let requests = FakeServer.requests(to: source)
        #expect(requests.count == 2)
        #expect(requests.last?.value(forHTTPHeaderField: "Range") == "bytes=\(half)-")
    }

    /// A quit mid-download leaves the part file; the next launch's download asks for the rest.
    @Test func aPartLeftByAQuitIsResumed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bytes.prefix(1000).write(to: folder.appending(path: archive.partName))
        let source = FakeServer.serve { request, _ in .serving(bytes, to: request) }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        // Progress picks up from what the part held.
        #expect(seen.first == .downloading(1000 / Double(bytes.count)))
        let requests = FakeServer.requests(to: source)
        #expect(requests.map { $0.value(forHTTPHeaderField: "Range") } == ["bytes=1000-"])
    }

    @Test func aDamagedArchiveIsRejectedAndFetchedAgain() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let bad = damaged(bytes)
        let source = FakeServer.serve { request, index in
            .serving(index == 0 ? bad : bytes, to: request)
        }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        let requests = FakeServer.requests(to: source)
        #expect(requests.count == 2)
        // From zero: the damaged bytes were dropped, not resumed from.
        #expect(requests.last?.value(forHTTPHeaderField: "Range") == nil)
    }

    @Test func anArchiveDamagedTwiceFailsAndStartTriesAgain() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let bad = damaged(bytes)
        let source = FakeServer.serve { request, index in
            .serving(index < 2 ? bad : bytes, to: request)
        }
        let downloader = downloader(archive, from: source)
        #expect(await states(of: downloader).last == .failed(.damaged))
        #expect(ModelDownloader.installed(archive, in: folder) == nil)
        let retried = await states(of: downloader)
        #expect(retried.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        #expect(FakeServer.requests(to: source).count == 3)
    }

    @Test func noNetworkFailsAsOfflineAndInstallsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, _) = try await packed()
        let source = FakeServer.serve { _, _ in .failing(.notConnectedToInternet) }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.offline))
        #expect(ModelDownloader.installed(archive, in: folder) == nil)
        #expect(FakeServer.requests(to: source).count == 1)
    }

    /// A server that sends more than the pinned size is cut off at it, never filling the disk.
    @Test func aBodyLongerThanThePinIsCutOff() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { _, _ in
            FakeServer.Reply(body: bytes + Data(count: bytes.count))
        }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.damaged))
        let part = folder.appending(path: archive.partName).path(percentEncoded: false)
        let size = (try? FileManager.default.attributesOfItem(atPath: part))?[.size] as? Int64
        #expect((size ?? 0) <= archive.byteCount)
        // Not fetched again: a source that overruns the pin would do it again.
        #expect(FakeServer.requests(to: source).count == 1)
    }

    @Test func aServerErrorFails() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, _) = try await packed()
        let source = FakeServer.serve { _, _ in FakeServer.Reply(status: 404) }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.server(404)))
    }

    /// A connection that keeps dropping is resumed a few times, then the download fails with
    /// the bytes so far kept for the next try.
    @Test func aConnectionThatKeepsDroppingFailsAsInterrupted() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { _, _ in
            FakeServer.Reply(body: bytes.prefix(10), failure: .networkConnectionLost)
        }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.interrupted))
        #expect(FakeServer.requests(to: source).count == ModelDownloader.resumes + 1)
    }

    @Test func anInstalledModelIsReadyWithoutARequest() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { request, _ in .serving(bytes, to: request) }
        _ = await states(of: downloader(archive, from: source))
        _ = await states(of: downloader(archive, from: source))
        #expect(FakeServer.requests(to: source).count == 1)
    }

    @Test func aNewPinRemovesTheOlderModel() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let older = folder.appending(path: "test-model-0123456789ab")
        let shared = folder.appending(path: "test-model-shared")
        for kept in [older, shared] {
            try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        }
        let source = FakeServer.serve { request, _ in .serving(bytes, to: request) }
        _ = await states(of: downloader(archive, from: source))
        #expect(!FileManager.default.fileExists(atPath: older.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: shared.path(percentEncoded: false)))
    }

    // MARK: Precedence

    @Test func theBundledModelWinsOverADownloadedOne() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { request, _ in .serving(bytes, to: request) }
        _ = await states(of: downloader(archive, from: source))
        let bundled = root.appending(path: "App.app/Contents/Resources/Models/test-model")
        #expect(
            ModelLocation.locate(bundled: bundled, downloads: folder, archive: archive)
                == .bundled(bundled))
        let installed = try #require(ModelDownloader.installed(archive, in: folder))
        #expect(
            ModelLocation.locate(bundled: nil, downloads: folder, archive: archive)
                == .downloaded(installed))
    }

    @Test func aModelWithoutItsMarkerIsMissing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = ModelArchive(
            name: "test-model", fileName: "test-model.aar",
            sha256: String(repeating: "a", count: 64),
            byteCount: 1, url: URL(string: "https://example.invalid/m.aar")!)
        #expect(ModelLocation.locate(bundled: nil, downloads: folder, archive: archive) == .missing)
        // Half unpacked, or another pin's: no marker naming this archive.
        let unpacked = folder.appending(path: archive.folderName)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        try Data("b".utf8).write(to: unpacked.appending(path: ModelDownloader.markerName))
        #expect(ModelLocation.locate(bundled: nil, downloads: folder, archive: archive) == .missing)
    }

    @Test func retiredNamesAreTheModelsUnderOtherPins() {
        let archive = ModelArchive(
            name: "parakeet-unified-en-0.6b", fileName: "p.aar",
            sha256: "166c261390e0" + String(repeating: "0", count: 52), byteCount: 1,
            url: URL(string: "https://example.invalid/m.aar")!)
        #expect(archive.isRetired("parakeet-unified-en-0.6b-0123456789ab"))
        #expect(archive.isRetired("parakeet-unified-en-0.6b-0123456789ab.aar.part"))
        #expect(archive.isRetired("parakeet-unified-en-0.6b-0123456789ab.unpacking-12"))
        #expect(!archive.isRetired(archive.folderName))
        #expect(!archive.isRetired(archive.partName))
        // The build's own model folder and shared encoder, in Awaaz's data folder.
        #expect(!archive.isRetired("parakeet-unified-en-0.6b"))
        #expect(!archive.isRetired("parakeet-unified-en-0.6b-shared"))
        #expect(!archive.isRetired("parakeet-unified-en-0.6b.manifest"))
    }

    // MARK: Source

    @Test func theEnvironmentThenTheDefaultsOverrideThePinnedURL() throws {
        let suite = NSTemporaryDirectory() + "awaaz-model-source-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pinned = ModelArchive.english
        #expect(ModelSource.url(for: pinned, environment: [:], defaults: defaults) == pinned.url)
        defaults.set("file:///tmp/model.aar", forKey: ModelSource.defaultsKey)
        #expect(
            ModelSource.url(for: pinned, environment: [:], defaults: defaults)
                == URL(string: "file:///tmp/model.aar"))
        let environment = [ModelSource.environmentKey: "https://mirror.example/model.aar"]
        #expect(
            ModelSource.url(for: pinned, environment: environment, defaults: defaults)
                == URL(string: "https://mirror.example/model.aar"))
        defaults.set("not a url", forKey: ModelSource.defaultsKey)
        #expect(ModelSource.url(for: pinned, environment: [:], defaults: defaults) == pinned.url)
    }

    @Test func onlyAModelInsideTheBundleSettles() {
        let app = URL(filePath: "/Applications/Awaaz.app")
        #expect(
            ModelHome.isInBundle(
                app.appending(path: "Contents/Resources/Models/m"), bundle: app))
        #expect(
            !ModelHome.isInBundle(
                URL(filePath: "/Users/someone/Library/Application Support/Awaaz/models/m"),
                bundle: app))
        #expect(!ModelHome.isInBundle(URL(filePath: "/Applications/Awaaz.app2/m"), bundle: app))
    }
}
