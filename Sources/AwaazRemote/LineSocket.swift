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
        let replaceable: Bool
        var answer = false
        var started = false
    }

    private struct IO {
        var inbox: LineBuffer
        var arrived: [Int32] = []
        var outbox: [Outgoing] = []
        var outboxBytes = 0
        var feed: ArraySlice<[UInt8]> = []
        var feedBytes = 0
        var answerLines = 0
        var drained: (@Sendable () -> Void)?
        var reader: (any DispatchSourceRead)?
        var writer: (any DispatchSourceWrite)?
        var closed = false
        var finishing = false
        var held = false
        var onClose: (@Sendable () -> Void)?
    }

    enum Kind {
        case event
        case update
        case end
    }

    private enum Queued {
        case queued
        case closed
        case full
    }

    // ADR 0015 D8
    static let requestLineLimit = 64 * 1024
    static let eventLineLimit = 4 * 1024 * 1024
    // ADR 0015 D5
    static let outboxLimit = 2 * eventLineLimit
    // ADR 0015 D15
    static let feedLowWater = 64 * 1024
    static let turnLimit = 4 * feedLowWater
    static let filesPerRead = 4
    // ADR 0015 D21
    static let finishLimit = DispatchTimeInterval.seconds(1)
    private static let headerSize = 12

    let fd: Int32
    private let queue: DispatchQueue
    private let outboxLimit: Int
    private let io: Mutex<IO>
    private let sources = DispatchGroup()

    init(
        fd: Int32, queue: DispatchQueue, outboxLimit: Int = LineSocket.outboxLimit,
        lineLimit: Int = LineSocket.requestLineLimit
    ) {
        self.fd = fd
        self.queue = queue
        self.outboxLimit = outboxLimit
        io = Mutex(IO(inbox: LineBuffer(limit: lineLimit)))
        Posix.nonBlocking(fd)
        var on: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    func start(
        onLine: @escaping @Sendable (Received) -> Void,
        onClose: @escaping @Sendable () -> Void
    ) {
        let reader = io.withLock { io -> (any DispatchSourceRead)? in
            guard !io.closed else { return nil }
            let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            reader.setEventHandler { [self] in
                let (lines, ended) = drain()
                for line in lines { onLine(line) }
                if ended { shut() }
            }
            sources.enter()
            reader.setCancelHandler { [sources] in sources.leave() }
            io.reader = reader
            io.onClose = onClose
            return reader
        }
        reader?.activate()
    }

    func write(
        _ bytes: [UInt8], file: Int32? = nil, as kind: Kind = .event, dropsWhenFull: Bool = false
    ) {
        let copy = file.map { fcntl($0, F_DUPFD_CLOEXEC, 0) }
        queue.async { [self] in put(bytes, file: copy, as: kind, dropsWhenFull: dropsWhenFull) }
    }

    func put(
        _ bytes: [UInt8], file copy: Int32? = nil, as kind: Kind = .event,
        dropsWhenFull: Bool = false
    ) {
        dispatchPrecondition(condition: .onQueue(queue))
        let queued = io.withLock { io -> Queued in
            guard !io.closed, !io.finishing else { return .closed }
            // ADR 0015 D9
            if kind != .event, let last = io.outbox.last, last.replaceable, !last.started {
                io.outboxBytes -= last.bytes.count
                io.outbox.removeLast()
            }
            guard io.outboxBytes + io.feedBytes + bytes.count <= outboxLimit else {
                return .full
            }
            // ADR 0015 D15
            if !io.feed.isEmpty, copy == nil {
                io.feed.append(bytes)
                io.feedBytes += bytes.count
                return .queued
            }
            let replaceable = kind == .update && copy == nil
            io.outbox.append(Outgoing(bytes: bytes[...], file: copy, replaceable: replaceable))
            io.outboxBytes += bytes.count
            return .queued
        }
        switch queued {
        case .queued:
            flush()
        case .closed:
            if let copy { Darwin.close(copy) }
        case .full:
            if let copy { Darwin.close(copy) }
            guard !dropsWhenFull else { return }
            Log.remote.error("closed a connection that stopped reading")
            shut()
        }
    }

    // ADR 0015 D15
    func write(
        answer lines: [[UInt8]], accepted: @escaping @Sendable () -> [[UInt8]]?,
        drained: @escaping @Sendable () -> Void
    ) {
        queue.async { [self] in
            guard let behind = accepted() else { return }
            let size = (lines + behind).reduce(0) { $0 + $1.count }
            let queued = io.withLock { io -> Queued in
                guard !io.closed, !io.finishing else { return .closed }
                guard io.outboxBytes + io.feedBytes + size <= outboxLimit else { return .full }
                assert(io.feed.isEmpty && io.answerLines == 0, "an earlier answer is still queued")
                io.feed += lines + behind
                io.feedBytes += size
                io.answerLines = lines.count
                io.drained = drained
                return .queued
            }
            switch queued {
            case .queued:
                flush()
            case .closed:
                break
            case .full:
                Log.remote.error("closed a connection whose answer passed the outbox limit")
                shut()
            }
        }
    }

    // ADR 0015 D16
    func cancelAnswer(with ending: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        io.withLock { io in
            let unsent = { (line: Outgoing) in line.answer && !line.started }
            let place = io.outbox.firstIndex(where: unsent) ?? io.outbox.endIndex
            guard place < io.outbox.endIndex || io.answerLines > 0 else { return }
            let behind = io.outbox[place...].filter { !unsent($0) }
            guard behind.allSatisfy({ $0.file == nil }) else {
                return assertionFailure("a file queued behind an answer")
            }
            io.outboxBytes -= io.outbox[place...].reduce(0) { $0 + $1.bytes.count }
            io.outbox.removeSubrange(place...)
            io.feedBytes -= io.feed.prefix(io.answerLines).reduce(0) { $0 + $1.count }
            let rest = io.feed.dropFirst(io.answerLines)
            io.answerLines = 0
            io.feed = [ending] + behind.map { Array($0.bytes) } + rest
            io.feedBytes += ending.count + behind.reduce(0) { $0 + $1.bytes.count }
        }
    }

    // ADR 0015 D21
    func finish(within limit: DispatchTimeInterval = LineSocket.finishLimit) {
        queue.async { [self] in
            let finishing = io.withLock { io -> Bool in
                guard !io.closed else { return false }
                io.finishing = true
                if io.held { io.reader?.resume() }
                io.held = false
                io.reader?.cancel()
                io.reader = nil
                return true
            }
            guard finishing else { return }
            flush()
            queue.asyncAfter(deadline: .now() + limit) { [self] in shut() }
        }
    }

    // ADR 0015 D5
    func hold(_ held: Bool) {
        io.withLock { io in
            guard !io.closed, io.held != held, let reader = io.reader else { return }
            io.held = held
            if held { reader.suspend() } else { reader.resume() }
        }
    }

    func close() {
        queue.async { [self] in shut() }
    }

    var isClosed: Bool { io.withLock { $0.closed || $0.finishing } }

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
        var taken = 0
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
                let (received, overflowed) = io.withLock { io in
                    io.arrived += files
                    let received = io.inbox.append(read).map { line in
                        defer { io.arrived = [] }
                        return Received(line: line, files: io.arrived)
                    }
                    return (received, io.arrived.count > Self.filesPerRead)
                }
                lines += received
                // ADR 0015 D10
                guard !overflowed else {
                    Log.remote.error("closed a connection that sent files without a line")
                    return (lines, true)
                }
                taken += count
                // ADR 0015 D16
                guard taken < Self.turnLimit else { return (lines, false) }
                continue
            }
            if count < 0, errno == EINTR { continue }
            return (lines, count == 0 || errno != EAGAIN)
        }
    }

    private func flush() {
        var sent = 0
        let (failed, more): (Bool, Bool) = io.withLock { io in
            while true {
                Self.refill(&io)
                guard var head = io.outbox.first else { break }
                // ADR 0015 D16
                guard sent < Self.turnLimit else { return (false, true) }
                let count =
                    if let file = head.file {
                        Self.send(head.bytes, file: file, on: fd)
                    } else {
                        head.bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
                    }
                if count > 0 {
                    if let file = head.file { Darwin.close(file) }
                    head.file = nil
                    head.started = true
                    head.bytes = head.bytes.dropFirst(count)
                    io.outboxBytes -= count
                    sent += count
                    if head.bytes.isEmpty {
                        io.outbox.removeFirst()
                    } else {
                        io.outbox[0] = head
                    }
                    continue
                }
                if count < 0, errno == EINTR { continue }
                guard count < 0, errno == EAGAIN else { return (true, false) }
                if io.writer == nil {
                    let writer = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
                    writer.setEventHandler { [self] in flush() }
                    sources.enter()
                    writer.setCancelHandler { [sources] in sources.leave() }
                    io.writer = writer
                    writer.activate()
                }
                return (false, false)
            }
            io.writer?.cancel()
            io.writer = nil
            return (false, false)
        }
        let drained = io.withLock { io -> (@Sendable () -> Void)? in
            guard io.feed.isEmpty else { return nil }
            defer { io.drained = nil }
            return io.drained
        }
        drained?()
        let finished = io.withLock { $0.finishing && $0.outbox.isEmpty && $0.feed.isEmpty }
        if failed || finished { shut() }
        if more { queue.async { [self] in flush() } }
    }

    private static func refill(_ io: inout IO) {
        while io.outboxBytes < feedLowWater, let line = io.feed.popFirst() {
            io.feedBytes -= line.count
            let answer = io.answerLines > 0
            io.answerLines = max(io.answerLines - 1, 0)
            io.outbox.append(
                Outgoing(bytes: line[...], file: nil, replaceable: false, answer: answer))
            io.outboxBytes += line.count
        }
    }

    // ADR 0015 D11
    private func shut() {
        let (first, onClose) = io.withLock { io -> (Bool, (@Sendable () -> Void)?) in
            guard !io.closed else { return (false, nil) }
            io.closed = true
            for file in io.arrived + io.outbox.compactMap(\.file) { Darwin.close(file) }
            io.arrived = []
            io.outbox = []
            io.outboxBytes = 0
            io.feed = []
            io.feedBytes = 0
            io.answerLines = 0
            io.drained = nil
            io.writer?.cancel()
            io.writer = nil
            if io.held { io.reader?.resume() }
            io.held = false
            io.reader?.cancel()
            io.reader = nil
            defer { io.onClose = nil }
            return (true, io.onClose)
        }
        guard first else { return }
        sources.notify(queue: queue) { [fd] in Darwin.close(fd) }
        onClose?()
    }
}
