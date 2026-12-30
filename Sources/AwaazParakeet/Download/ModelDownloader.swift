import AppleArchive
import CryptoKit
import Foundation
import System
import os

// ADR 0002 D151
/// Downloads a model archive into the models folder, checks its SHA-256 against the pin and unpacks it.
public actor ModelDownloader {
    /// Where the download is.
    public enum State: Equatable, Sendable {
        case idle
        /// The share of the archive downloaded so far, 0 to 1.
        case downloading(Double)
        case verifying
        case unpacking
        /// Unpacked and ready to load, in this folder.
        case ready(URL)
        case failed(Failure)
    }

    /// Why a download stopped.
    public enum Failure: Error, Equatable, Sendable {
        /// The Mac is offline.
        case offline
        /// The connection kept dropping, and the last tries added next to nothing.
        case interrupted
        /// The archive did not match its pinned SHA-256, twice.
        case damaged
        /// The server answered with this status.
        case server(Int)
        /// The models folder could not be written, or the archive not unpacked.
        case disk(String)
    }

    // ADR 0002 D197
    static let silenceLimit: TimeInterval = 30
    // ADR 0014 D17
    static let markerName = ".archive-sha256"

    private let archive: ModelArchive
    private let source: URL
    private let folder: URL
    private let configuration: URLSessionConfiguration
    private let resumeDelay: Duration
    private var state = State.idle
    private var watchers: [UUID: AsyncStream<State>.Continuation] = [:]
    private var job: Task<Void, Never>?

    /// A downloader for archive from source into folder.
    public init(
        archive: ModelArchive, source: URL, folder: URL,
        configuration: URLSessionConfiguration = .default,
        resumeDelay: Duration = .milliseconds(500)
    ) {
        self.archive = archive
        self.source = source
        self.folder = folder
        self.configuration = configuration
        self.resumeDelay = resumeDelay
    }

    /// The unpacked model for `archive` in `folder`, nil until one is fully installed.
    public nonisolated static func installed(_ archive: ModelArchive, in folder: URL) -> URL? {
        let directory = folder.appending(path: archive.folderName, directoryHint: .isDirectory)
        let marker = directory.appending(path: markerName)
        guard (try? String(contentsOf: marker, encoding: .utf8)) == archive.sha256 else {
            return nil
        }
        return directory
    }

    public var currentState: State { state }

    /// The state now and at every change.
    public func updates() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream<State>.makeStream()
        let id = UUID()
        continuation.yield(state)
        watchers[id] = continuation
        continuation.onTermination = { _ in
            Task { await self.forgetWatcher(id) }
        }
        return stream
    }

    /// Starts the download, unless one is running or the model is ready; after a failure it resumes from the part file.
    public func start() {
        guard job == nil else { return }
        if case .ready = state { return }
        job = Task {
            await run()
            job = nil
        }
    }

    /// Waits for the download under way, if any, to end.
    public func finished() async {
        await job?.value
    }

    private func forgetWatcher(_ id: UUID) {
        watchers[id] = nil
    }

    private func set(_ new: State) {
        guard new != state else { return }
        state = new
        for watcher in watchers.values {
            watcher.yield(new)
        }
    }

    private func run() async {
        if let installed = Self.installed(archive, in: folder) {
            set(.ready(installed))
            return
        }
        var budget = resumeBudget()
        let begun = partSize()
        var hasDropped = false
        var freshTries = 1
        while true {
            do {
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true)
                try await fetch()
                set(.verifying)
                let part = folder.appending(path: archive.partName)
                let digest = try await Self.sha256(of: part)
                guard digest == archive.sha256 else {
                    // ADR 0014 D18
                    try? FileManager.default.removeItem(at: part)
                    Log.parakeet.error(
                        "model archive damaged, SHA-256 \(digest, privacy: .public) is not the pinned one"
                    )
                    guard freshTries > 0 else { throw Failure.damaged }
                    freshTries -= 1
                    budget = resumeBudget()
                    continue
                }
                set(.unpacking)
                let installed = try await install(part)
                set(.ready(installed))
                Log.parakeet.notice("model downloaded and unpacked")
                return
            } catch let failure as Failure
                where failure == .interrupted
                || failure == .offline && (hasDropped || partSize() != begun)
            {
                // ADR 0002 D196
                hasDropped = true
                guard let delay = budget.delay(having: partSize()) else {
                    Log.parakeet.error(
                        "model download failed after its resumes: \(String(describing: failure))")
                    set(.failed(failure))
                    return
                }
                Log.parakeet.notice("model download dropped, resuming")
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    set(.failed(.interrupted))
                    return
                }
            } catch let failure as Failure {
                Log.parakeet.error("model download failed: \(String(describing: failure))")
                set(.failed(failure))
                return
            } catch {
                Log.parakeet.error("model download failed: \(error)")
                set(.failed(.disk(error.localizedDescription)))
                return
            }
        }
    }

    private func partSize() -> Int64 {
        let part = folder.appending(path: archive.partName).path(percentEncoded: false)
        return (try? FileManager.default.attributesOfItem(atPath: part))?[.size] as? Int64 ?? 0
    }

    private func resumeBudget() -> ResumeBudget {
        ResumeBudget(byteCount: archive.byteCount, having: partSize(), firstDelay: resumeDelay)
    }

    private func fetch() async throws {
        let part = folder.appending(path: archive.partName)
        let manager = FileManager.default
        var have = partSize()
        if have > archive.byteCount {
            try? manager.removeItem(at: part)
            have = 0
        }
        if have == archive.byteCount { return }
        if !manager.fileExists(atPath: part.path(percentEncoded: false)) {
            guard manager.createFile(atPath: part.path(percentEncoded: false), contents: nil)
            else { throw Failure.disk("The models folder cannot be written.") }
        }
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }
        var request = URLRequest(url: source, timeoutInterval: Self.silenceLimit)
        if have > 0 {
            request.setValue("bytes=\(have)-", forHTTPHeaderField: "Range")
        }
        var written = have
        set(.downloading(fraction(of: written)))
        do {
            for try await event in Transfer.events(for: request, in: configuration) {
                switch event {
                case .response(let status, let rangeStart):
                    switch status {
                    case 206? where rangeStart == have:
                        try handle.seek(toOffset: UInt64(have))
                    case 200?, nil:
                        // ADR 0002 D28
                        try handle.truncate(atOffset: 0)
                        written = 0
                    case 206?, 416?:
                        // ADR 0002 D29
                        try handle.truncate(atOffset: 0)
                        throw Failure.interrupted
                    case let status?:
                        throw Failure.server(status)
                    }
                case .data(let data):
                    // ADR 0014 D19
                    guard written + Int64(data.count) <= archive.byteCount else {
                        try handle.truncate(atOffset: 0)
                        throw Failure.damaged
                    }
                    try handle.write(contentsOf: data)
                    let before = fraction(of: written)
                    written += Int64(data.count)
                    let after = fraction(of: written)
                    // ADR 0014 D20
                    if (after * 100).rounded(.down) != (before * 100).rounded(.down) {
                        set(.downloading(after))
                    }
                }
            }
        } catch let error as URLError {
            throw Self.failure(for: error)
        }
        // ADR 0002 D30
        guard written == archive.byteCount else { throw Failure.interrupted }
        set(.downloading(1))
    }

    private func fraction(of written: Int64) -> Double {
        guard archive.byteCount > 0 else { return 0 }
        return min(1, Double(written) / Double(archive.byteCount))
    }

    static func failure(for error: URLError) -> Failure {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
            .cannotFindHost, .dnsLookupFailed:
            .offline
        default:
            .interrupted
        }
    }

    // ADR 0014 D21
    private func install(_ part: URL) async throws -> URL {
        let manager = FileManager.default
        let final = folder.appending(path: archive.folderName, directoryHint: .isDirectory)
        let staging = folder.appending(
            path: "\(archive.folderName).unpacking-\(ProcessInfo.processInfo.processIdentifier)",
            directoryHint: .isDirectory)
        try? manager.removeItem(at: staging)
        do {
            try await Self.unpack(part, into: staging)
        } catch {
            try? manager.removeItem(at: staging)
            throw Failure.disk("The model could not be unpacked.")
        }
        try archive.sha256.write(
            to: staging.appending(path: Self.markerName), atomically: true, encoding: .utf8)
        try? manager.removeItem(at: final)
        try manager.moveItem(at: staging, to: final)
        try? manager.removeItem(at: part)
        removeRetired()
        return final
    }

    private func removeRetired() {
        let manager = FileManager.default
        guard
            let entries = try? manager.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false))
        else { return }
        for entry in entries where archive.isRetired(entry) {
            try? manager.removeItem(at: folder.appending(path: entry))
            Log.parakeet.notice("removed \(entry, privacy: .public), an older downloaded model")
        }
    }

    @concurrent
    static func sha256(of file: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let piece = try handle.read(upToCount: 4 << 20), !piece.isEmpty {
            hasher.update(data: piece)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @concurrent
    static func unpack(_ archive: URL, into folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard
            let file = ArchiveByteStream.fileStream(
                path: FilePath(archive.path(percentEncoded: false)), mode: .readOnly,
                options: [], permissions: FilePermissions(rawValue: 0o644))
        else { throw Failure.disk("The archive cannot be read.") }
        defer { try? file.close() }
        guard let decompressed = ArchiveByteStream.decompressionStream(readingFrom: file),
            let decoded = ArchiveStream.decodeStream(readingFrom: decompressed)
        else { throw Failure.disk("The archive cannot be read.") }
        defer {
            try? decoded.close()
            try? decompressed.close()
        }
        guard
            let extract = ArchiveStream.extractStream(
                extractingTo: FilePath(folder.path(percentEncoded: false)),
                flags: [.ignoreOperationNotPermitted])
        else { throw Failure.disk("The models folder cannot be written.") }
        do {
            _ = try ArchiveStream.process(readingFrom: decoded, writingTo: extract)
            try extract.close()
        } catch {
            try? extract.close()
            throw error
        }
    }
}
