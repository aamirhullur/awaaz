import Darwin
import Foundation
import os

/// Owner only access to the store's folder: the folder and every folder under it 0700, every
/// file in them 0600 (the database and its journal, the sealed audio, the key files, the
/// scratch recordings). SQLite gives a journal or WAL file the mode of its database, so a
/// database locked here keeps its later journals locked too.
///
/// File protection classes are left alone. On this Mac (Apple silicon, macOS 27, checked
/// 2026-10-06) every file in the user's folders already reports
/// `completeUntilFirstUserAuthentication`, and asking for `.none` or writing with
/// `.noFileProtection` still gives that class, so setting it changes nothing; `.complete` would
/// make the store unreadable while the screen is locked, under a take or a prune.
public enum FolderLock {
    /// The mode of the folder and every folder in it.
    public static let directoryMode: mode_t = 0o700
    /// The mode of every file in them.
    public static let fileMode: mode_t = 0o600

    /// Sets `directory` and everything under it to owner only wherever the mode differs, as
    /// every launch does so a folder an older build or another tool loosened is put right.
    /// Symbolic links are skipped, never followed. An item that vanishes on the way (a journal
    /// SQLite just removed) is not an error; one that refuses is logged and the rest go on.
    /// Returns how many items it changed.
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

    /// Sets one folder's or file's mode. Returns whether it changed.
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
