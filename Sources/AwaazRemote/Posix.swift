import AwaazCore
import Darwin

enum Posix {
    static func address(_ path: String) throws(RemoteError) -> sockaddr_un {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !bytes.isEmpty, bytes.count < capacity else { throw .pathTooLong }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
        }
        return address
    }

    static func streamSocket() throws(RemoteError) -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw failure("socket") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    static func bind(_ fd: Int32, to path: String) throws(RemoteError) {
        var address = try address(path)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else { throw failure("bind") }
    }

    // ADR 0015 D6
    static func connect(_ fd: Int32, to path: String) throws(RemoteError) {
        var address = try address(path)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            if code == ENOENT || code == ECONNREFUSED { throw .notRunning }
            throw .system(call: "connect", errno: code)
        }
    }

    enum Entry: Equatable {
        case nothing
        case socket
        case other
    }

    static func entry(at path: String) throws(RemoteError) -> Entry {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if errno == ENOENT { return .nothing }
            throw failure("lstat")
        }
        return info.st_mode & S_IFMT == S_IFSOCK ? .socket : .other
    }

    static func folder(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "." }
        return slash == path.startIndex ? "/" : String(path[..<slash])
    }

    static func requireOwnFolder(_ folder: String, owner: uid_t) throws(RemoteError) {
        var info = stat()
        guard lstat(folder, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == owner,
            info.st_mode & 0o077 == 0
        else { throw .unsafeFolder(folder) }
    }

    // ADR 0015 D4
    static func openLock(_ path: String) throws(RemoteError) -> Int32 {
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard fd >= 0 else {
            if errno == ELOOP { throw .occupied(path) }
            throw failure("open")
        }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw .occupied(path)
        }
        return fd
    }

    // ADR 0015 D19
    static func caller(of fd: Int32) -> String? {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid > 0,
            var caller = process(pid)
        else { return nil }
        for _ in 0..<passedLimit {
            guard passed.contains(caller.name), let parent = process(caller.parent) else { break }
            caller = parent
        }
        return Printable.cleaned(caller.name, keepingLines: false)
    }

    static let commandName = "awaaz"
    static let passed: Set<String> = [
        commandName, "sh", "bash", "zsh", "fish", "dash", "login", "env",
    ]
    static let passedLimit = 8

    private static func process(_ pid: pid_t) -> (name: String, parent: pid_t)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else {
            return nil
        }
        let name = withUnsafeBytes(of: info.pbi_name) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let short = withUnsafeBytes(of: info.pbi_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let chosen = name.isEmpty ? short : name
        return chosen.isEmpty ? nil : (chosen, pid_t(info.pbi_ppid))
    }

    static func nonBlocking(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    }

    static func failure(_ call: String) -> RemoteError {
        .system(call: call, errno: errno)
    }
}
