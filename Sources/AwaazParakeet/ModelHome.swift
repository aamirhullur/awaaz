import AwaazCore
import CryptoKit
import Darwin
import Foundation
import Synchronization
import os

// ADR 0014 D26
package enum ModelHome {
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
    package static func settled(_ bundled: URL) async -> URL {
        // ADR 0014 D29
        guard isInBundle(bundled) else { return bundled }
        return await settled(bundled, into: home(for: bundled))
    }

    // ADR 0012 D65
    static func settled(
        _ bundled: URL, into home: URL?, whileWaiting: @escaping @Sendable () -> Void = {}
    ) async -> URL {
        await Blocking.run { settle(bundled, into: home, whileWaiting: whileWaiting) }
    }

    static func isInBundle(_ models: URL, bundle: URL = Bundle.main.bundleURL) -> Bool {
        let root = bundle.standardizedFileURL.path(percentEncoded: false)
        let path = models.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    // ADR 0014 D28
    static func settle(
        _ bundled: URL, into home: URL?, whileWaiting: () -> Void = {},
        locking: (Int32, Int32) -> Int32 = { flock($0, $1) }
    ) -> URL {
        guard let home else { return bundled }
        do {
            try FileManager.default.createDirectory(
                at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
            let held = try lock(beside: home, whileWaiting: whileWaiting, locking: locking)
            defer { if let held { close(held) } }
            return try settleBundled(bundled, into: home)
        } catch {
            Log.parakeet.error(
                "models could not settle outside the bundle, loading in place: \(error)")
            return bundled
        }
    }

    // ADR 0014 D28
    private static func lock(
        beside home: URL, whileWaiting: () -> Void, locking: (Int32, Int32) -> Int32
    ) throws -> Int32? {
        let file = open(
            home.appendingPathExtension("lock").path(percentEncoded: false),
            O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var result = locking(file, LOCK_EX | LOCK_NB)
        if result != 0, errno == EWOULDBLOCK {
            whileWaiting()
            repeat { result = locking(file, LOCK_EX) } while result != 0 && errno == EINTR
        }
        guard result == 0 else {
            let code = errno
            close(file)
            // ADR 0014 D108
            guard code == ENOTSUP || code == EOPNOTSUPP else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            if !settlesUnlocked.exchange(true, ordering: .relaxed) {
                Log.parakeet.notice(
                    "the models' cache folder cannot lock files, so settling does not wait for other processes"
                )
            }
            return nil
        }
        return file
    }

    private static let settlesUnlocked = Atomic(false)

    private static func settleBundled(_ bundled: URL, into home: URL) throws -> URL {
        let manager = FileManager.default
        removeRetired(beside: home, keeping: bundled.deletingLastPathComponent())
        removeLeftovers(beside: home)
        let recordFile = home.appendingPathExtension("record")
        let record = try? JSONDecoder().decode(Record.self, from: Data(contentsOf: recordFile))
        let shipped = try identities(of: bundled)
        let settled = try? identities(of: home)
        // ADR 0014 D105
        if let record, record.bundle == shipped, record.settled == settled { return home }
        let wanted = try fingerprint(of: bundled)
        if let settled {
            let known = record?.settled == settled ? record?.fingerprint : nil
            if (known ?? (try? fingerprint(of: home))) == wanted {
                save(Record(bundle: shipped, settled: settled, fingerprint: wanted), to: recordFile)
                return home
            }
        }
        let staging = home.appendingPathExtension(
            "partial-\(ProcessInfo.processInfo.processIdentifier)")
        // ADR 0014 D30
        try manager.copyItem(at: bundled, to: staging)
        try? manager.removeItem(at: recordFile)
        try? manager.removeItem(at: home)
        do {
            try manager.moveItem(at: staging, to: home)
        } catch {
            try? manager.removeItem(at: staging)
            throw error
        }
        if let published = try? identities(of: home) {
            save(Record(bundle: shipped, settled: published, fingerprint: wanted), to: recordFile)
        }
        Log.parakeet.notice("models settled outside the bundle, compiled once from now on")
        return home
    }

    // ADR 0014 D105
    struct Record: Codable, Equatable {
        let bundle: [String]
        let settled: [String]
        let fingerprint: String
    }

    private static func save(_ record: Record, to file: URL) {
        do {
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
        } catch {
            Log.parakeet.error("models settled, but their record could not be written: \(error)")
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
            guard !shipped.contains(where: { suffix(of: entry, for: $0) != nil }) else {
                continue
            }
            try? manager.removeItem(at: entry)
            Log.parakeet.notice(
                "removed the settled copy of \(entry.lastPathComponent, privacy: .public), a model this build no longer ships"
            )
        }
    }

    // ADR 0014 D33
    // ADR 0014 D105
    private static func removeLeftovers(beside home: URL) {
        let manager = FileManager.default
        guard
            let siblings = try? manager.contentsOfDirectory(
                at: home.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        else { return }
        for sibling in siblings {
            guard let rest = suffix(of: sibling, for: home.lastPathComponent),
                rest.hasPrefix(".partial") || rest == ".fingerprint"
            else { continue }
            try? manager.removeItem(at: sibling)
        }
    }

    // ADR 0014 D106
    private static func suffix(of entry: URL, for model: String) -> Substring? {
        let name = entry.lastPathComponent
        guard name.count >= model.count else { return nil }
        let rest = name.dropFirst(model.count)
        guard rest.isEmpty || rest.hasPrefix(".") else { return nil }
        let spelled = entry.deletingLastPathComponent().appending(path: model + rest)
        guard let item = volumeItem(entry), item == volumeItem(spelled) else { return nil }
        return rest
    }

    private static func volumeItem(_ url: URL) -> [Int]? {
        guard
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: url.path(percentEncoded: false)),
            let volume = attributes[.systemNumber] as? Int,
            let item = attributes[.systemFileNumber] as? Int
        else { return nil }
        return [volume, item]
    }

    private struct File {
        let path: String
        let size: Int
        let item: Int
        let modified: Double
    }

    private static func files(in directory: URL) throws -> [File] {
        guard
            let entries = FileManager.default.enumerator(
                atPath: directory.path(percentEncoded: false))
        else { throw CocoaError(.fileReadNoSuchFile) }
        var files: [File] = []
        for case let path as String in entries {
            let attributes = entries.fileAttributes ?? [:]
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            files.append(
                File(
                    path: path, size: attributes[.size] as? Int ?? -1,
                    item: attributes[.systemFileNumber] as? Int ?? -1,
                    modified: (attributes[.modificationDate] as? Date)?
                        .timeIntervalSinceReferenceDate ?? -1))
        }
        return files
    }

    // ADR 0014 D105
    static func identities(of directory: URL) throws -> [String] {
        try files(in: directory).map { "\($0.path)\t\($0.size)\t\($0.item)\t\($0.modified)" }
            .sorted()
    }

    // ADR 0014 D34
    // ADR 0014 D104
    static func fingerprint(of directory: URL) throws -> String {
        try files(in: directory).map { file in
            let sum = try digest(of: directory.appending(path: file.path), size: file.size)
            return "\(file.path)\t\(file.size)\t\(sum)"
        }.sorted().joined(separator: "\n")
    }

    static let pieceBytes = 16 << 20

    // ADR 0014 D34
    private static func digest(of file: URL, size: Int) throws -> String {
        let count = max(1, (size + pieceBytes - 1) / pieceBytes)
        let pieces = Mutex([String?](repeating: nil, count: count))
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let sum = try? digest(of: file, piece: index)
            pieces.withLock { $0[index] = sum }
        }
        let sums = pieces.withLock { $0 }.compactMap { $0 }
        guard sums.count == count else { throw CocoaError(.fileReadUnknown) }
        return hex(SHA256.hash(data: Data(sums.joined(separator: "\n").utf8)))
    }

    private static let readBytes = 1 << 20

    // ADR 0014 D107
    private static func digest(of file: URL, piece: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(piece * pieceBytes))
        var hasher = SHA256()
        var left = pieceBytes
        while left > 0 {
            let read = try autoreleasepool {
                let data = try handle.read(upToCount: min(left, readBytes)) ?? Data()
                hasher.update(data: data)
                return data.count
            }
            guard read > 0 else { break }
            left -= read
        }
        return hex(hasher.finalize())
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
