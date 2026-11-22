import Darwin
import Foundation
import os

// ADR 0007 D84
/// Owner only access to the store's folder: every folder under it 0700, every file in them 0600.
public enum FolderLock {
    /// The mode of the folder and every folder in it.
    public static let directoryMode: mode_t = 0o700
    /// The mode of every file in them.
    public static let fileMode: mode_t = 0o600

    // ADR 0007 D83
    /// Sets `directory` and everything under it to owner only wherever the mode differs, and returns how many items it changed.
    @discardableResult
    public static func apply(to directory: URL) -> Int {
        var changed = 0
        let root = directory.path(percentEncoded: false)
        if lock(root) { changed += 1 }
        let items = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil, options: [],
            errorHandler: { url, error in
                Log.store.error(
                    "could not list \(url.path(percentEncoded: false), privacy: .public): \(error)")
                return true
            })
        while let url = items?.nextObject() as? URL {
            if lock(url.path(percentEncoded: false)) { changed += 1 }
        }
        if changed > 0 {
            Log.store.notice("tightened \(changed) items in the store folder to owner only")
        }
        return changed
    }

    private static func lock(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if errno != ENOENT {
                Log.store.error("could not read \(path, privacy: .public): errno \(errno)")
            }
            return false
        }
        let type = info.st_mode & S_IFMT
        guard type == S_IFDIR || type == S_IFREG else { return false }
        let wanted = type == S_IFDIR ? directoryMode : fileMode
        guard info.st_mode & 0o7777 != wanted else { return false }
        guard chmod(path, wanted) == 0 else {
            if errno != ENOENT {
                Log.store.error("could not lock \(path, privacy: .public): errno \(errno)")
            }
            return false
        }
        return true
    }
}
