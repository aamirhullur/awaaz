import CryptoKit
import Foundation
import Synchronization
import os

// ADR 0014 D26
package enum ModelHome {
    private final class Settlement: Sendable {
        let lock = Mutex(())
    }

    // ADR 0014 D28
    private static let settlements = Mutex<[URL: Settlement]>([:])

    // ADR 0014 D27
    static func home(for bundled: URL) -> URL? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        return home(
            for: bundled,
            in: URL.cachesDirectory.appending(path: bundleID).appending(path: "Models"))
    }

    // ADR 0014 D106
    static func home(for bundled: URL, in models: URL) -> URL? {
        guard let name = try? bundled.resourceValues(forKeys: [.nameKey]).name else { return nil }
        return models.appending(path: name)
    }

    // ADR 0014 D28
    package static func settle(_ bundled: URL) -> URL {
        // ADR 0014 D29
        guard isInBundle(bundled) else { return bundled }
        return settle(bundled, into: home(for: bundled))
    }

    static func isInBundle(_ models: URL, bundle: URL = Bundle.main.bundleURL) -> Bool {
        let root = bundle.standardizedFileURL.path(percentEncoded: false)
        let path = models.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    static func settle(_ bundled: URL, into home: URL?) -> URL {
        guard let home else { return bundled }
        let destination = home.standardizedFileURL
        let settlement = settlements.withLock { locks in
            if let existing = locks[destination] { return existing }
            let new = Settlement()
            locks[destination] = new
            return new
        }
        return settlement.lock.withLock { _ in settleBundled(bundled, into: home) }
    }

    private static func settleBundled(_ bundled: URL, into home: URL) -> URL {
        let fingerprintFile = home.appendingPathExtension("fingerprint")
        let manager = FileManager.default
        // ADR 0014 D105
        func settled(_ wanted: String) -> Bool {
            guard (try? fingerprint(of: home)) == wanted else { return false }
            if (try? String(contentsOf: fingerprintFile, encoding: .utf8)) != wanted {
                try? wanted.write(to: fingerprintFile, atomically: true, encoding: .utf8)
            }
            return true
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
            // ADR 0014 D30
            try manager.copyItem(at: bundled, to: staging)
            // ADR 0002 D33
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

    // ADR 0014 D31
    static func removeRetired(beside home: URL, keeping bundledModels: URL) {
        let manager = FileManager.default
        guard
            let shipped = try? manager.contentsOfDirectory(
                atPath: bundledModels.path(percentEncoded: false)),
            let settled = try? manager.contentsOfDirectory(
                at: home.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        else { return }
        for entry in settled {
            // ADR 0014 D32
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

    // ADR 0014 D33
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

    // ADR 0014 D34
    // ADR 0014 D104
    static func fingerprint(of directory: URL) throws -> String {
        guard
            let files = FileManager.default.enumerator(
                atPath: directory.path(percentEncoded: false))
        else { throw CocoaError(.fileReadNoSuchFile) }
        var lines: [String] = []
        for case let path as String in files {
            guard files.fileAttributes?[.type] as? FileAttributeType == .typeRegular else {
                continue
            }
            let size = files.fileAttributes?[.size] as? Int ?? -1
            let sample = try sample(of: directory.appending(path: path), size: size)
            lines.append("\(path)\t\(size)\t\(sample)")
        }
        return lines.sorted().joined(separator: "\n")
    }

    static let sampleBytes = 64 * 1024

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
