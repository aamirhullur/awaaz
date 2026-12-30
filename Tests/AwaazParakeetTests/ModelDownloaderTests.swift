import AwaazTestSupport
import CryptoKit
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

private final class Kept: Sendable {
    private let bytes = Mutex<Int64?>(nil)
    var size: Int64? { bytes.withLock { $0 } }
    func record(_ size: Int64?) { bytes.withLock { $0 = size } }
}

@Suite struct ModelDownloaderTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "awaaz-model-download-\(UUID().uuidString)")

    var folder: URL { root.appending(path: "models") }

    // ADR 0013 D210
    private func packed() async throws -> (archive: ModelArchive, bytes: Data) {
        let model = root.appending(path: "source/model")
        let weights = model.appending(path: "Encoder.mlmodelc/weights.bin")
        try FileManager.default.createDirectory(
            at: weights.deletingLastPathComponent(), withIntermediateDirectories: true)
        // ADR 0013 D211
        var noise = Data(count: 256 * 1024)
        noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try noise.write(to: weights)
        try Data("{}".utf8).write(to: model.appending(path: "vocab.json"))
        let file = root.appending(path: "source/model.aar")
        // ADR 0013 D212
        let aa = try await ChildProcess.run(
            URL(filePath: "/usr/bin/aa"),
            [
                "archive", "-d", model.path(percentEncoded: false), "-o",
                file.path(percentEncoded: false),
            ])
        try #require(aa.succeeded, "\(aa.report)")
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

    // ADR 0013 D209
    private func pacing(
        _ downloader: ModelDownloader, with pace: FakeServer.Pace
    ) async -> Task<Void, Never> {
        let updates = await downloader.updates()
        return Task {
            for await state in updates {
                switch state {
                case .downloading(let fraction) where fraction > 0: pace.took()
                case .ready, .failed: return
                default: continue
                }
            }
        }
    }

    private func states(of downloader: ModelDownloader) async -> [ModelDownloader.State] {
        let updates = await downloader.updates()
        await downloader.start()
        await downloader.finished()
        var seen: [ModelDownloader.State] = []
        // ADR 0013 D213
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
        let pace = FakeServer.Pace()
        let source = FakeServer.serve { request, _ in
            var reply = FakeServer.Reply.serving(bytes, to: request)
            reply.pace = pace
            return reply
        }
        let loading = downloader(archive, from: source)
        let pacing = await pacing(loading, with: pace)
        let seen = await states(of: loading)
        pacing.cancel()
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
        let part = folder.appending(path: archive.partName).path(percentEncoded: false)
        let kept = Kept()
        let pace = FakeServer.Pace()
        let source = FakeServer.serve { request, index in
            guard index == 0 else {
                kept.record(
                    (try? FileManager.default.attributesOfItem(atPath: part))?[.size] as? Int64)
                return .serving(bytes, to: request)
            }
            return FakeServer.Reply(
                body: bytes.prefix(bytes.count / 2), failure: .networkConnectionLost, pace: pace)
        }
        let loading = downloader(archive, from: source)
        let pacing = await pacing(loading, with: pace)
        let seen = await states(of: loading)
        pacing.cancel()
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        let requests = FakeServer.requests(to: source)
        #expect(requests.count == 2)
        // ADR 0013 D315
        let resumedFrom = try #require(kept.size)
        #expect(resumedFrom > 0)
        #expect(requests.last?.value(forHTTPHeaderField: "Range") == "bytes=\(resumedFrom)-")
    }

    // ADR 0014 D35
    @Test func aPartLeftByAQuitIsResumed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bytes.prefix(1000).write(to: folder.appending(path: archive.partName))
        let source = FakeServer.serve { request, _ in .serving(bytes, to: request) }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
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
        // ADR 0014 D36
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

    // ADR 0002 D196
    @Test func aPartLeftByAQuitStillFailsAtOnceWithoutANetwork() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bytes.prefix(1000).write(to: folder.appending(path: archive.partName))
        let source = FakeServer.serve { _, _ in .failing(.notConnectedToInternet) }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.offline))
        #expect(FakeServer.requests(to: source).count == 1)
    }

    // ADR 0002 D196
    @Test(arguments: [URLError.Code.networkConnectionLost, .notConnectedToInternet])
    func aShortLossOfTheNetworkIsRiddenOut(drop: URLError.Code) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let pace = FakeServer.Pace()
        let source = FakeServer.serve { request, index in
            switch index {
            case 0:
                FakeServer.Reply(
                    body: Data(bytes.prefix(bytes.count / 2)), failure: drop, pace: pace)
            case 1...ResumeBudget.resumes - 1: .failing(.notConnectedToInternet)
            default: .serving(bytes, to: request)
            }
        }
        let loading = downloader(archive, from: source)
        let pacing = await pacing(loading, with: pace)
        let seen = await states(of: loading)
        pacing.cancel()
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        #expect(FakeServer.requests(to: source).count == ResumeBudget.resumes + 1)
    }

    // ADR 0002 D196
    @Test func aNetworkGoneForGoodAfterADropFailsAsOffline() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { _, index in
            index == 0
                ? FakeServer.Reply(
                    body: Data(bytes.prefix(bytes.count / 2)), failure: .networkConnectionLost)
                : .failing(.notConnectedToInternet)
        }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.offline))
        #expect(FakeServer.requests(to: source).count == ResumeBudget.resumes + 1)
    }

    // ADR 0014 D37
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
        #expect(FakeServer.requests(to: source).count == 1)
    }

    @Test func aServerErrorFails() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, _) = try await packed()
        let source = FakeServer.serve { _, _ in FakeServer.Reply(status: 404) }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.server(404)))
    }

    // ADR 0014 D38
    @Test func aConnectionThatKeepsDroppingFailsAsInterrupted() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { _, _ in
            FakeServer.Reply(body: bytes.prefix(10), failure: .networkConnectionLost)
        }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.interrupted))
        #expect(FakeServer.requests(to: source).count == ResumeBudget.resumes + 1)
    }

    // ADR 0002 D196
    @Test func aConnectionThatDropsAllTheWayStillFinishesInOneStart() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let piece = bytes.count / 40 + 1
        let source = FakeServer.serve { request, _ in
            var reply = FakeServer.Reply.serving(bytes, to: request)
            reply.body = Data(reply.body.prefix(piece))
            return reply
        }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        let asked = FakeServer.requests(to: source).map { $0.value(forHTTPHeaderField: "Range") }
        #expect(asked == [nil] + (1..<40).map { "bytes=\($0 * piece)-" })
    }

    // ADR 0002 D196
    @Test func bytesFetchedAgainFromZeroAreNoHeadway() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { _, _ in
            FakeServer.Reply(body: Data(bytes.prefix(bytes.count / 2)))
        }
        #expect(await states(of: downloader(archive, from: source)).last == .failed(.interrupted))
        #expect(FakeServer.requests(to: source).count == ResumeBudget.resumes + 1)
    }

    // ADR 0002 D29
    @Test func aRangeNotAskedForStartsOverFromZero() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { request, index in
            switch index {
            case 0: FakeServer.Reply(body: Data(bytes.prefix(bytes.count / 2)))
            case 1:
                FakeServer.Reply(
                    status: 206,
                    headers: ["Content-Range": "bytes 7-\(bytes.count - 1)/\(bytes.count)"],
                    body: Data(bytes.dropFirst(7)))
            default: .serving(bytes, to: request)
            }
        }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        let asked = FakeServer.requests(to: source).map { $0.value(forHTTPHeaderField: "Range") }
        #expect(asked == [nil, "bytes=\(bytes.count / 2)-", nil])
    }

    // ADR 0002 D197
    @Test func everyRequestCarriesTheSilenceLimit() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (archive, bytes) = try await packed()
        let source = FakeServer.serve { request, index in
            index == 0 ? .failing(.timedOut) : .serving(bytes, to: request)
        }
        let seen = await states(of: downloader(archive, from: source))
        #expect(seen.last == ModelDownloader.installed(archive, in: folder).map { .ready($0) })
        let limits = FakeServer.requests(to: source).map(\.timeoutInterval)
        #expect(limits == [ModelDownloader.silenceLimit, ModelDownloader.silenceLimit])
    }

    // ADR 0002 D196
    @Test func waitsGrowUntilATryAddsAThousandth() {
        var budget = ResumeBudget(byteCount: 100_000, having: 500, firstDelay: .seconds(1))
        #expect(budget.delay(having: 500) == .seconds(1))
        #expect(budget.delay(having: 540) == .seconds(2))
        #expect(budget.delay(having: 599) == .seconds(4))
        #expect(budget.delay(having: 600) == .seconds(1))
        #expect(budget.delay(having: 0) == .seconds(2))
        for _ in 0..<4 { #expect(budget.delay(having: 600) == .seconds(4)) }
        #expect(budget.delay(having: 699) == nil)
        #expect(budget.delay(having: 700) == .seconds(1))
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
        #expect(!archive.isRetired("parakeet-unified-en-0.6b"))
        #expect(!archive.isRetired("parakeet-unified-en-0.6b-shared"))
        #expect(!archive.isRetired("parakeet-unified-en-0.6b.manifest"))
    }

    @Test func theEnvironmentThenTheDefaultsOverrideThePinnedURL() throws {
        let defaults = TestDefaults()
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
                URL(filePath: "/Library/Application Support/Awaaz/models/m"),
                bundle: app))
        #expect(!ModelHome.isInBundle(URL(filePath: "/Applications/Awaaz.app2/m"), bundle: app))
    }
}
