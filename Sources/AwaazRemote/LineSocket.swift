import Darwin
import Dispatch
import Synchronization
import os

final class LineSocket: Sendable {
    private struct IO {
        var inbox = LineBuffer()
        var outbox: [UInt8] = []
        var reader: (any DispatchSourceRead)?
        var writer: (any DispatchSourceWrite)?
        var closed = false
        var onClose: (@Sendable () -> Void)?
    }

    static let outboxLimit = 1024 * 1024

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
        onLine: @escaping @Sendable (LineBuffer.Line) -> Void,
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

    func write(_ bytes: [UInt8]) {
        queue.async { [self] in
            let fits = io.withLock { io in
                guard !io.closed else { return true }
                guard io.outbox.count + bytes.count <= outboxLimit else { return false }
                io.outbox += bytes
                return true
            }
            guard fits else {
                Log.remote.error("closed a connection that stopped reading")
                return shut()
            }
            flush()
        }
    }

    func close() {
        queue.async { [self] in shut() }
    }

    private func drain() -> (lines: [LineBuffer.Line], ended: Bool) {
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        var lines: [LineBuffer.Line] = []
        while true {
            let count = chunk.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                let read = chunk[..<count]
                lines += io.withLock { $0.inbox.append(read) }
                continue
            }
            if count < 0, errno == EINTR { continue }
            return (lines, count == 0 || errno != EAGAIN)
        }
    }

    private func flush() {
        let failed: Bool = io.withLock { io in
            while !io.outbox.isEmpty {
                let count = io.outbox.withUnsafeBytes {
                    Darwin.write(fd, $0.baseAddress, $0.count)
                }
                if count > 0 {
                    io.outbox.removeFirst(count)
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
            io.outbox = []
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
