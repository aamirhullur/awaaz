import Darwin
import Foundation
import SQLite3
import Synchronization

nonisolated enum DiskMeter {
    nonisolated enum Kind: Int, CaseIterable { case database, journal, wal, other }

    nonisolated struct Count {
        var writes = 0
        var bytes = 0
        var syncs = 0
        var truncates = 0
        var reads = 0
    }

    nonisolated struct Tally {
        var kinds = [Count](repeating: Count(), count: Kind.allCases.count)
        var newJournals = 0
        var deletes = 0
        var writeTime: UInt64 = 0
        var syncTime: UInt64 = 0
        var fileTime: UInt64 = 0
        var readTime: UInt64 = 0

        subscript(_ kind: Kind) -> Count { kinds[kind.rawValue] }
        var bytes: Int { kinds.reduce(0) { $0 + $1.bytes } }
        var writes: Int { kinds.reduce(0) { $0 + $1.writes } }
        var syncs: Int { kinds.reduce(0) { $0 + $1.syncs } }
        var reads: Int { kinds.reduce(0) { $0 + $1.reads } }
    }

    private static let tally = Mutex(Tally())
    nonisolated(unsafe) private static var real: UnsafeMutablePointer<sqlite3_vfs>?
    nonisolated(unsafe) private static let originals =
        UnsafeMutablePointer<sqlite3_io_methods>.allocate(capacity: 4)
    nonisolated(unsafe) private static let tables =
        UnsafeMutablePointer<sqlite3_io_methods>.allocate(capacity: 4)
    private static let adopted = Mutex<Set<Int>>([])

    static func take() -> Tally {
        tally.withLock {
            let now = $0
            $0 = Tally()
            return now
        }
    }

    static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

    static func install() {
        guard real == nil else { return }
        typealias Find =
            @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutablePointer<sqlite3_vfs>?
        typealias Register = @convention(c) (UnsafeMutablePointer<sqlite3_vfs>?, Int32) -> Int32
        let library = cipher()
        let find = unsafeBitCast(dlsym(library, "sqlite3_vfs_find")!, to: Find.self)
        let register = unsafeBitCast(dlsym(library, "sqlite3_vfs_register")!, to: Register.self)
        let found = find(nil)!
        real = found
        let metered = UnsafeMutablePointer<sqlite3_vfs>.allocate(capacity: 1)
        metered.initialize(to: found.pointee)
        metered.pointee.pNext = nil
        metered.pointee.zName = UnsafePointer<CChar>(strdup("metered")!)
        metered.pointee.xOpen = { _, name, file, flags, out in
            DiskMeter.open(name, file, flags, out)
        }
        metered.pointee.xDelete = { _, name, sync in DiskMeter.delete(name, sync) }
        precondition(register(metered, 1) == SQLITE_OK)
    }

    private static func cipher() -> UnsafeMutableRawPointer {
        for index in 0..<_dyld_image_count() {
            guard let name = _dyld_get_image_name(index) else { continue }
            guard String(cString: name).hasSuffix("/GRDB") else { continue }
            if let library = dlopen(name, RTLD_NOW | RTLD_NOLOAD) { return library }
        }
        fatalError("GRDB is not loaded")
    }

    private static func open(
        _ name: UnsafePointer<CChar>?, _ file: UnsafeMutablePointer<sqlite3_file>?, _ flags: Int32,
        _ out: UnsafeMutablePointer<Int32>?
    ) -> Int32 {
        guard let real, let file else { return SQLITE_CANTOPEN }
        let start = now()
        let code = real.pointee.xOpen(real, name, file, flags, out)
        let took = now() - start
        let kind: Kind =
            if flags & SQLITE_OPEN_MAIN_DB != 0 {
                .database
            } else if flags & SQLITE_OPEN_MAIN_JOURNAL != 0 {
                .journal
            } else if flags & SQLITE_OPEN_WAL != 0 {
                .wal
            } else {
                .other
            }
        if code == SQLITE_OK, let methods = file.pointee.pMethods {
            adopt(methods.pointee, for: kind.rawValue)
            file.pointee.pMethods = UnsafePointer(tables + kind.rawValue)
        }
        tally.withLock {
            $0.fileTime += took
            if kind == .journal, flags & SQLITE_OPEN_CREATE != 0 { $0.newJournals += 1 }
        }
        return code
    }

    private static func delete(_ name: UnsafePointer<CChar>?, _ sync: Int32) -> Int32 {
        guard let real else { return SQLITE_IOERR }
        let start = now()
        let code = real.pointee.xDelete(real, name, sync)
        let took = now() - start
        tally.withLock {
            $0.fileTime += took
            $0.deletes += 1
        }
        return code
    }

    private static func adopt(_ methods: sqlite3_io_methods, for kind: Int) {
        adopted.withLock { adopted in
            guard adopted.insert(kind).inserted else { return }
            (originals + kind).initialize(to: methods)
            var table = methods
            table.xRead = { file, data, amount, offset in
                DiskMeter.read(file, data, amount, offset)
            }
            table.xWrite = { file, data, amount, offset in
                DiskMeter.write(file, data, amount, offset)
            }
            table.xSync = { file, flags in DiskMeter.sync(file, flags) }
            table.xTruncate = { file, size in DiskMeter.truncate(file, size) }
            (tables + kind).initialize(to: table)
        }
    }

    private static func kind(of file: UnsafeMutablePointer<sqlite3_file>?) -> Int {
        guard let methods = file?.pointee.pMethods else { return Kind.other.rawValue }
        return UnsafePointer(tables).distance(to: methods)
    }

    private static func read(
        _ file: UnsafeMutablePointer<sqlite3_file>?, _ data: UnsafeMutableRawPointer?,
        _ amount: Int32, _ offset: Int64
    ) -> Int32 {
        let kind = kind(of: file)
        let start = now()
        let code = originals[kind].xRead(file, data, amount, offset)
        let took = now() - start
        tally.withLock {
            $0.kinds[kind].reads += 1
            $0.readTime += took
        }
        return code
    }

    private static func write(
        _ file: UnsafeMutablePointer<sqlite3_file>?, _ data: UnsafeRawPointer?, _ amount: Int32,
        _ offset: Int64
    ) -> Int32 {
        let kind = kind(of: file)
        let start = now()
        let code = originals[kind].xWrite(file, data, amount, offset)
        let took = now() - start
        tally.withLock {
            $0.kinds[kind].writes += 1
            $0.kinds[kind].bytes += Int(amount)
            $0.writeTime += took
        }
        return code
    }

    private static func sync(_ file: UnsafeMutablePointer<sqlite3_file>?, _ flags: Int32) -> Int32 {
        let kind = kind(of: file)
        let start = now()
        let code = originals[kind].xSync(file, flags)
        let took = now() - start
        tally.withLock {
            $0.kinds[kind].syncs += 1
            $0.syncTime += took
        }
        return code
    }

    private static func truncate(
        _ file: UnsafeMutablePointer<sqlite3_file>?, _ size: Int64
    ) -> Int32 {
        let kind = kind(of: file)
        let start = now()
        let code = originals[kind].xTruncate(file, size)
        let took = now() - start
        tally.withLock {
            $0.kinds[kind].truncates += 1
            $0.fileTime += took
        }
        return code
    }
}
