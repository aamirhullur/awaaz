import Darwin
import Dispatch
import Synchronization
import os

final class LineSocket: Sendable {
    struct Received: Sendable {
        let line: LineBuffer.Line
        let files: [Int32]
    }

    private struct Outgoing {
        var bytes: ArraySlice<UInt8>
        var file: Int32?
    }

    private struct IO {
        var inbox = LineBuffer()
        var arrived: [Int32] = []
        var outbox: [Outgoing] = []
        var outboxBytes = 0
        var reader: (any DispatchSourceRead)?
        var writer: (any DispatchSourceWrite)?
        var closed = false
        var onClose: (@Sendable () -> Void)?
    }

    // ADR 0015 D5
    static let outboxLimit = 1024 * 1024
    static let filesPerRead = 4
    private static let headerSize = 12

    let fd: Int32
    private let queue: DispatchQueue
    private let outboxLimit: Int
    private let io = Mutex(IO())

    init(fd: Int32, queue: DispatchQueue, outboxLimit: Int = LineSocket.outboxLimit) {
        self.fd = fd
        self.queue = queue
        self.outboxLimit = outboxLimit
        Posix.nonBlocking(fd)
        var on: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    func start(
        onLine: @escaping @Sendable (Received) -> Void,
        onClose: @escaping @Sendable () -> Void
    ) {
        let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let fd = fd
        reader.setEventHandler { [self] in
            let (lines, ended) = drain()
            for line in lines { onLine(line) }
            if ended { shut() }
        }
        reader.setCancelHandler { Darwin.close(fd) }
        io.withLock { io in
            io.reader = reader
            io.onClose = onClose
        }
        reader.activate()
    }

    func write(_ bytes: [UInt8], file: Int32? = nil) {
        let copy = file.map { fcntl($0, F_DUPFD_CLOEXEC, 0) }
        queue.async { [self] in
            let fits = io.withLock { io in
                guard !io.closed else { return true }
                guard io.outboxBytes + bytes.count <= outboxLimit else { return false }
                io.outbox.append(Outgoing(bytes: bytes[...], file: copy))
                io.outboxBytes += bytes.count
                return true
            }
            guard fits else {
                if let copy { Darwin.close(copy) }
                Log.remote.error("closed a connection that stopped reading")
                return shut()
            }
            flush()
        }
    }

    func close() {
        queue.async { [self] in shut() }
    }

    static func send(_ bytes: ArraySlice<UInt8>, file: Int32, on fd: Int32) -> Int {
        var control = [UInt8](repeating: 0, count: headerSize + MemoryLayout<Int32>.size)
        control.withUnsafeMutableBytes { raw in
            raw.storeBytes(of: UInt32(raw.count), toByteOffset: 0, as: UInt32.self)
            raw.storeBytes(of: SOL_SOCKET, toByteOffset: 4, as: Int32.self)
            raw.storeBytes(of: SCM_RIGHTS, toByteOffset: 8, as: Int32.self)
            raw.storeBytes(of: file, toByteOffset: headerSize, as: Int32.self)
        }
        var data = Array(bytes)
        return data.withUnsafeMutableBytes { body in
            control.withUnsafeMutableBytes { rights in
                var vector = iovec(iov_base: body.baseAddress, iov_len: body.count)
                return withUnsafeMutablePointer(to: &vector) { vector in
                    var message = msghdr(
                        msg_name: nil, msg_namelen: 0, msg_iov: vector, msg_iovlen: 1,
                        msg_control: rights.baseAddress, msg_controllen: socklen_t(rights.count),
                        msg_flags: 0)
                    return sendmsg(fd, &message, 0)
                }
            }
        }
    }

    private static func files(in control: UnsafeRawBufferPointer, length: Int) -> [Int32] {
        var files: [Int32] = []
        var offset = 0
        while offset + headerSize <= length {
            let size = Int(control.load(fromByteOffset: offset, as: UInt32.self))
            let level = control.load(fromByteOffset: offset + 4, as: Int32.self)
            let kind = control.load(fromByteOffset: offset + 8, as: Int32.self)
            guard size >= headerSize, offset + size <= length else { break }
            if level == SOL_SOCKET, kind == SCM_RIGHTS {
                let count = (size - headerSize) / MemoryLayout<Int32>.size
                for index in 0..<count {
                    files.append(
                        control.loadUnaligned(
                            fromByteOffset: offset + headerSize + index * 4, as: Int32.self))
                }
            }
            offset += (size + 3) & ~3
        }
        return files
    }

    private func drain() -> (lines: [Received], ended: Bool) {
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        var control = [UInt8](
            repeating: 0, count: Self.headerSize + Self.filesPerRead * MemoryLayout<Int32>.size)
        var lines: [Received] = []
        while true {
            let (count, files) = chunk.withUnsafeMutableBytes { body in
                control.withUnsafeMutableBytes { rights in
                    var vector = iovec(iov_base: body.baseAddress, iov_len: body.count)
                    return withUnsafeMutablePointer(to: &vector) { vector in
                        var message = msghdr(
                            msg_name: nil, msg_namelen: 0, msg_iov: vector, msg_iovlen: 1,
                            msg_control: rights.baseAddress,
                            msg_controllen: socklen_t(rights.count), msg_flags: 0)
                        let count = recvmsg(fd, &message, 0)
                        let files =
                            count > 0
                            ? Self.files(
                                in: UnsafeRawBufferPointer(rights),
                                length: Int(message.msg_controllen)) : []
                        return (count, files)
                    }
                }
            }
            if count > 0 {
                for file in files { _ = fcntl(file, F_SETFD, FD_CLOEXEC) }
                let read = chunk[..<count]
                lines += io.withLock { io in
                    io.arrived += files
                    return io.inbox.append(read).map { line in
                        defer { io.arrived = [] }
                        return Received(line: line, files: io.arrived)
                    }
                }
                continue
            }
            if count < 0, errno == EINTR { continue }
            return (lines, count == 0 || errno != EAGAIN)
        }
    }

    private func flush() {
        let failed: Bool = io.withLock { io in
            while var head = io.outbox.first {
                let count =
                    if let file = head.file {
                        Self.send(head.bytes, file: file, on: fd)
                    } else {
                        head.bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
                    }
                if count > 0 {
                    if let file = head.file { Darwin.close(file) }
                    head.file = nil
                    head.bytes = head.bytes.dropFirst(count)
                    io.outboxBytes -= count
                    if head.bytes.isEmpty {
                        io.outbox.removeFirst()
                    } else {
                        io.outbox[0] = head
                    }
                    continue
                }
                if count < 0, errno == EINTR { continue }
                guard count < 0, errno == EAGAIN else { return true }
                if io.writer == nil {
                    let writer = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
                    writer.setEventHandler { [self] in flush() }
                    io.writer = writer
                    writer.activate()
                }
                return false
            }
            io.writer?.cancel()
            io.writer = nil
            return false
        }
        if failed { shut() }
    }

    private func shut() {
        let onClose = io.withLock { io -> (@Sendable () -> Void)? in
            guard !io.closed else { return nil }
            io.closed = true
            for file in io.arrived + io.outbox.compactMap(\.file) { Darwin.close(file) }
            io.arrived = []
            io.outbox = []
            io.outboxBytes = 0
            io.writer?.cancel()
            io.writer = nil
            if let reader = io.reader {
                reader.cancel()
            } else {
                Darwin.close(fd)
            }
            defer { io.onClose = nil }
            return io.onClose
        }
        onClose?()
    }
}
