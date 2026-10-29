import AppleArchive
import CryptoKit
import Foundation
import System
import os

/// Downloads a model archive into the models folder, checks its SHA-256 against the pin and
/// unpacks it, for a build that does not carry the model (script/build.sh with
/// AWAAZ_BUNDLE_MODELS=0). The bytes go to a part file in the models folder as they arrive, so
/// a dropped connection, a quit or a crash resumes from where it stopped with a Range request
/// rather than from zero. The models folder is in Application Support, never Caches, which
/// macOS purges when the disk runs low.
///
/// A dropped connection is tried again a few times on its own; no connection at all, a server
/// error or a second damaged archive ends in `failed`, and `start()` tries again.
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
        /// The connection dropped, more times than are tried again.
        case interrupted
        /// The archive did not match its pinned SHA-256, twice.
        case damaged
        /// The server answered with this status.
        case server(Int)
        /// The models folder could not be written, or the archive not unpacked.
        case disk(String)
    }

    /// How many times a dropped connection is resumed before the download fails.
    static let resumes = 3
    /// The file inside an unpacked model that names the archive it came from, written last.
    static let markerName = ".archive-sha256"

    private let archive: ModelArchive
    private let source: URL
    private let folder: URL
    private let configuration: URLSessionConfiguration
    /// How long the download waits before resuming a dropped connection.
    private let resumeDelay: Duration
    private var state = State.idle
    private var watchers: [UUID: AsyncStream<State>.Continuation] = [:]
    private var job: Task<Void, Never>?

    /// A downloader for `archive` from `source` into `folder`; tests pass a configuration whose
    /// protocol classes answer every request, and no delay before a resume.
    public init(
        archive: ModelArchive, source: URL, folder: URL,
        configuration: URLSessionConfiguration = .default,
        resumeDelay: Duration = .seconds(2)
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

    /// Starts the download, unless one is running or the model is ready; after a failure it
    /// starts again from what the part file holds.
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
        var resumesLeft = Self.resumes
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
                    // A resume that stitched the wrong bytes, or a bad copy on the server:
                    // dropped, and fetched once more from zero.
                    try? FileManager.default.removeItem(at: part)
                    Log.parakeet.error(
                        "model archive damaged, SHA-256 \(digest, privacy: .public) is not the pinned one"
                    )
                    guard freshTries > 0 else { throw Failure.damaged }
                    freshTries -= 1
                    continue
                }
                set(.unpacking)
                let installed = try await install(part)
                set(.ready(installed))
                Log.parakeet.notice("model downloaded and unpacked")
                return
            } catch Failure.interrupted where resumesLeft > 0 {
                resumesLeft -= 1
                Log.parakeet.notice("model download dropped, resuming")
                do {
                    try await Task.sleep(for: resumeDelay)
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

    /// Fetches the archive into the part file, resuming from what it already holds.
    private func fetch() async throws {
        let part = folder.appending(path: archive.partName)
        let manager = FileManager.default
        var have =
            (try? manager.attributesOfItem(atPath: part.path(percentEncoded: false)))?[
                .size] as? Int64 ?? 0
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
        var request = URLRequest(url: source)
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
                        // A whole body: a server that ignores Range, or a file:// source.
                        try handle.truncate(atOffset: 0)
                        written = 0
                    case 206?, 416?:
                        // A range other than the one asked for: start over from zero.
                        try handle.truncate(atOffset: 0)
                        throw Failure.interrupted
                    case let status?:
                        throw Failure.server(status)
                    }
                case .data(let data):
                    // More than the pin is never written: a server that keeps sending would
                    // fill the disk. Leaving the loop ends the stream, which cancels the transfer.
                    guard written + Int64(data.count) <= archive.byteCount else {
                        try handle.truncate(atOffset: 0)
                        throw Failure.damaged
                    }
                    try handle.write(contentsOf: data)
                    let before = fraction(of: written)
                    written += Int64(data.count)
                    let after = fraction(of: written)
                    // A step per percent: a 600 MB archive arrives in tens of thousands of pieces.
                    if (after * 100).rounded(.down) != (before * 100).rounded(.down) {
                        set(.downloading(after))
                    }
                }
            }
        } catch let error as URLError {
            throw Self.failure(for: error)
        }
        // A body that ended short of the pin; one past it stopped above.
        guard written == archive.byteCount else { throw Failure.interrupted }
        set(.downloading(1))
    }

    private func fraction(of written: Int64) -> Double {
        guard archive.byteCount > 0 else { return 0 }
        return min(1, Double(written) / Double(archive.byteCount))
    }

    /// A transfer error as a failure: no way to the server, or a connection that dropped.
    static func failure(for error: URLError) -> Failure {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
            .cannotFindHost, .dnsLookupFailed:
            .offline
        default:
            .interrupted
        }
    }

    /// Unpacks the verified archive beside its final folder, marks it as this archive's and
    /// moves it into place, then drops the archive and every older model's leftovers.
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

    /// Drops the folders, parts and staging folders of models under an older pin.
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

    /// The SHA-256 of `file` in lowercase hex, read in 4 MB pieces off the actor.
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

    /// Extracts the Apple Archive at `archive` into `folder`, off the actor.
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
