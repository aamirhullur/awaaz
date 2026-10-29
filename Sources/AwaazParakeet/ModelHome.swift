import CryptoKit
import Foundation
import os

/// Keeps the bundled models in one folder outside the app bundle, which a new build leaves alone
/// unless the models themselves changed, so CoreML compiles them once per model rather than once
/// per build. CoreML keys what it compiles to the model files themselves, and every build copies
/// fresh ones into the bundle: each install then spent about a minute of full CPU and Neural
/// Engine compiling on its first load, and the compile cache grew by tens of MB each time (203
/// entries, 774 MB on 2026-10-02).
enum ModelHome {
    /// The folder `bundled` settles into: Caches/<bundle id>/Models/<model>, so Awaaz and Awaaz
    /// Dev each keep their own and the system may purge it, costing one copy and one compile.
    static func home(for bundled: URL) -> URL? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        return URL.cachesDirectory.appending(path: bundleID).appending(path: "Models")
            .appending(path: bundled.lastPathComponent)
    }

    /// The settled copy of `bundled`: the existing one when its files match the bundle's by
    /// relative path, size and a sample of their bytes, otherwise a fresh clone that replaces
    /// it. Falls back to `bundled` itself for an unbundled build or when the copy fails, so the
    /// models always load.
    ///
    /// Two processes may settle the same folder at once (script/run.sh prewarms the models in
    /// one process and the app loads them in the next; a crash relaunch overlaps the old
    /// process): each clones into a staging folder of its own, and the one that finds the home
    /// already settled by the other keeps it and drops its clone.
    static func settle(_ bundled: URL) -> URL {
        // A downloaded model already sits outside the bundle, in a folder no build replaces.
        guard isInBundle(bundled) else { return bundled }
        return settle(bundled, into: home(for: bundled))
    }

    /// Whether `models` is inside the running app's bundle, as a bundled model is.
    static func isInBundle(_ models: URL, bundle: URL = Bundle.main.bundleURL) -> Bool {
        let root = bundle.standardizedFileURL.path(percentEncoded: false)
        let path = models.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// `settle(_:)` into `home`, for tests.
    static func settle(_ bundled: URL, into home: URL?) -> URL {
        guard let home else { return bundled }
        let fingerprintFile = home.appendingPathExtension("fingerprint")
        let manager = FileManager.default
        func settled(_ wanted: String) -> Bool {
            (try? String(contentsOf: fingerprintFile, encoding: .utf8)) == wanted
                && manager.fileExists(atPath: home.path(percentEncoded: false))
        }
        removeRetired(beside: home, keeping: bundled.deletingLastPathComponent())
        do {
            let wanted = try fingerprint(of: bundled)
            if settled(wanted) { return home }
            try manager.createDirectory(
                at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
            removeStaleStaging(beside: home)
            let staging = home.appendingPathExtension(
                "partial-\(ProcessInfo.processInfo.processIdentifier)")
            // A clone on APFS: no extra disk, and done in milliseconds.
            try manager.copyItem(at: bundled, to: staging)
            // Another process may have settled the same models while this one cloned.
            if settled(wanted) {
                try? manager.removeItem(at: staging)
                return home
            }
            try? manager.removeItem(at: fingerprintFile)
            try? manager.removeItem(at: home)
            do {
                try manager.moveItem(at: staging, to: home)
            } catch {
                try? manager.removeItem(at: staging)
                if settled(wanted) { return home }
                throw error
            }
            try wanted.write(to: fingerprintFile, atomically: true, encoding: .utf8)
            Log.parakeet.notice("models settled outside the bundle, compiled once from now on")
            return home
        } catch {
            Log.parakeet.error(
                "models could not settle outside the bundle, loading in place: \(error)")
            return bundled
        }
    }

    /// Drops the settled copies, fingerprints and staging folders beside `home` of models the
    /// bundle in `bundledModels` no longer carries: a model a newer build stopped shipping stayed
    /// in Caches for good, its blocks no longer shared with any bundle (461 MB of an old engine
    /// on 2026-10-28).
    static func removeRetired(beside home: URL, keeping bundledModels: URL) {
        let manager = FileManager.default
        guard
            let shipped = try? manager.contentsOfDirectory(
                atPath: bundledModels.path(percentEncoded: false)),
            let settled = try? manager.contentsOfDirectory(
                at: home.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        else { return }
        for entry in settled {
            // "name", "name.fingerprint" and "name.partial-<pid>" all belong to model "name",
            // and a name may hold dots of its own ("parakeet-unified-en-0.6b").
            let file = entry.lastPathComponent
            guard !shipped.contains(where: { file == $0 || file.hasPrefix($0 + ".") }) else {
                continue
            }
            try? manager.removeItem(at: entry)
            Log.parakeet.notice(
                "removed the settled copy of \(entry.lastPathComponent, privacy: .public), a model this build no longer ships"
            )
        }
    }

    /// Drops the staging folders a process that died mid-settle left beside `home`.
    private static func removeStaleStaging(beside home: URL) {
        let manager = FileManager.default
        let prefix = home.lastPathComponent + ".partial"
        guard
            let siblings = try? manager.contentsOfDirectory(
                at: home.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        else { return }
        let alive = "\(prefix)-\(ProcessInfo.processInfo.processIdentifier)"
        for sibling in siblings
        where sibling.lastPathComponent.hasPrefix(prefix) && sibling.lastPathComponent != alive {
            try? manager.removeItem(at: sibling)
        }
    }

    /// Every file under `directory` as its relative path, size and a digest of its first and
    /// last `sampleBytes`, one per line, sorted. The sample catches a model converted again to
    /// the same size, which a size alone let through; hashing whole files would read 600 MB at
    /// every launch.
    static func fingerprint(of directory: URL) throws -> String {
        let root = directory.standardizedFileURL.path(percentEncoded: false)
        guard
            let files = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        else { throw CocoaError(.fileReadNoSuchFile) }
        var lines: [String] = []
        for case let file as URL in files {
            let values = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            let path = file.standardizedFileURL.path(percentEncoded: false)
            let size = values.fileSize ?? -1
            lines.append(
                "\(path.dropFirst(root.count))\t\(size)\t\(try sample(of: file, size: size))")
        }
        return lines.sorted().joined(separator: "\n")
    }

    static let sampleBytes = 64 * 1024

    /// A short digest of the first and last `sampleBytes` of `file`.
    private static func sample(of file: URL, size: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        if let head = try handle.read(upToCount: sampleBytes) { hasher.update(data: head) }
        if size > sampleBytes {
            try handle.seek(toOffset: UInt64(max(sampleBytes, size - sampleBytes)))
            if let tail = try handle.read(upToCount: sampleBytes) { hasher.update(data: tail) }
        }
        return hasher.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
