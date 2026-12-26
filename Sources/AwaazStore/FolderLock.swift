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

    // ADR 0007 D122
    @discardableResult
    static func applyToTop(of directory: URL) -> Int {
        walk(directory, descends: false, while: { true }, file: { _, _ in })
    }

    // ADR 0007 D83
    @discardableResult
    static func apply(
        to directory: URL, while goesOn: () -> Bool = { true },
        file: (_ folder: String, _ name: String) -> Void = { _, _ in }
    ) -> Int {
        walk(directory, descends: true, while: goesOn, file: file)
    }

    private static func walk(
        _ directory: URL, descends: Bool, while goesOn: () -> Bool,
        file: (_ folder: String, _ name: String) -> Void
    ) -> Int {
        var changed = 0
        let root = directory.path(percentEncoded: false)
        guard lock(root, in: AT_FDCWD, flags: 0, path: root, changed: &changed) != nil else {
            return 0
        }
        var folders = [""]
        while let folder = folders.popLast(), goesOn() {
            let path = folder.isEmpty ? root : "\(root)/\(folder)"
            let descriptor = open(
                path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | (folder.isEmpty ? 0 : O_NOFOLLOW))
            guard descriptor >= 0, let items = fdopendir(descriptor) else {
                report(errno, "list", path)
                if descriptor >= 0 { close(descriptor) }
                continue
            }
            defer { closedir(items) }
            if descends, StoreTrace.trial == .bulk || StoreTrace.trial == .bulkPausing {
                let buffer = UnsafeMutableRawBufferPointer.allocate(
                    byteCount: 65_536, alignment: 8)
                defer { buffer.deallocate() }
                reading: while goesOn() {
                    guard let items = nextItems(in: descriptor, buffer) else {
                        report(errno, "list", path)
                        break
                    }
                    guard !items.isEmpty else { break }
                    for item in items {
                        guard goesOn() else { break reading }
                        let type =
                            item.isLocked
                            ? (item.type == VREG.rawValue ? S_IFREG : S_IFDIR)
                            : lock(
                                item.name, in: descriptor, path: "\(path)/\(item.name)",
                                changed: &changed)
                        if type == S_IFREG {
                            file(folder, item.name)
                        } else if type == S_IFDIR {
                            folders.append(folder.isEmpty ? item.name : "\(folder)/\(item.name)")
                        }
                    }
                }
                continue
            }
            while goesOn() {
                errno = 0
                guard let item = readdir(items) else {
                    if errno != 0 { report(errno, "list", path) }
                    break
                }
                let name = Self.name(of: item)
                guard name != ".", name != ".." else { continue }
                let type = lock(name, in: descriptor, path: "\(path)/\(name)", changed: &changed)
                if type == S_IFREG {
                    file(folder, name)
                } else if type == S_IFDIR, descends {
                    folders.append(folder.isEmpty ? name : "\(folder)/\(name)")
                }
            }
        }
        if changed > 0 {
            Log.store.notice("tightened \(changed) items in the store folder to owner only")
        }
        return changed
    }

    // ADR 0007 D122
    private struct Item {
        let name: String
        let type: UInt32
        let isLocked: Bool
    }

    // ADR 0007 D122
    private static func nextItems(
        in folder: Int32, _ buffer: UnsafeMutableRawBufferPointer
    ) -> [Item]? {
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr =
            attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_ERROR)
            | attrgroup_t(ATTR_CMN_NAME) | known
        let count = getattrlistbulk(
            folder, &wanted, buffer.baseAddress!, buffer.count, UInt64(FSOPT_PACK_INVAL_ATTRS))
        guard count >= 0 else { return nil }
        var items: [Item] = []
        var start = 0
        for _ in 0..<count {
            let entry = UnsafeRawBufferPointer(rebasing: buffer[start...])
            let length = Int(entry.load(as: UInt32.self))
            let returned = entry.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
            let error = entry.loadUnaligned(fromByteOffset: 24, as: UInt32.self)
            let name = entry.loadUnaligned(fromByteOffset: 28, as: attrreference_t.self)
            let type = entry.loadUnaligned(fromByteOffset: 36, as: UInt32.self)
            let mode = entry.loadUnaligned(fromByteOffset: 40, as: UInt32.self) & 0o7777
            let isKnown = error == 0 && returned.commonattr & known == known
            let isLocked =
                type == VREG.rawValue && mode == UInt32(fileMode)
                || type == VDIR.rawValue && mode == UInt32(directoryMode)
            items.append(
                Item(
                    name: String(
                        cString: entry.baseAddress!.advanced(by: 28 + Int(name.attr_dataoffset))
                            .assumingMemoryBound(to: CChar.self)),
                    type: type, isLocked: isKnown && isLocked))
            start += length
        }
        return items
    }

    private static let known = attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_ACCESSMASK)

    private static func name(of item: UnsafeMutablePointer<dirent>) -> String {
        let offset = MemoryLayout<dirent>.offset(of: \.d_name)!
        return String(
            cString: UnsafeRawPointer(item).advanced(by: offset).assumingMemoryBound(
                to: CChar.self))
    }

    private static func lock(
        _ name: String, in folder: Int32, flags: Int32 = AT_SYMLINK_NOFOLLOW,
        path: @autoclosure () -> String, changed: inout Int
    ) -> mode_t? {
        var info = stat()
        guard fstatat(folder, name, &info, flags) == 0 else {
            report(errno, "read", path())
            return nil
        }
        let type = info.st_mode & S_IFMT
        guard type == S_IFDIR || type == S_IFREG else { return nil }
        let wanted = type == S_IFDIR ? directoryMode : fileMode
        guard info.st_mode & 0o7777 != wanted else { return type }
        guard fchmodat(folder, name, wanted, flags) == 0 else {
            report(errno, "lock", path())
            return type
        }
        changed += 1
        return type
    }

    private static func report(_ code: Int32, _ action: String, _ path: String) {
        guard code != ENOENT else { return }
        Log.store.error(
            "could not \(action, privacy: .public) \(path, privacy: .public): errno \(code)")
    }
}
