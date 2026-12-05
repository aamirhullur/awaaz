import Darwin
import Dispatch
import Synchronization
import Testing

@testable import AwaazRemote

@Suite struct TurnLimitTests {
    final class Count: Sendable {
        let value = Mutex(0)
    }

    static let roomy: Int32 = 2 * 1024 * 1024

    static func pair() throws -> (near: Int32, far: Int32) {
        var pair: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        var size = roomy
        let length = socklen_t(MemoryLayout<Int32>.size)
        for (end, option) in [
            (pair[0], SO_SNDBUF), (pair[0], SO_RCVBUF), (pair[1], SO_SNDBUF), (pair[1], SO_RCVBUF),
        ] {
            try #require(setsockopt(end, SOL_SOCKET, option, &size, length) == 0)
        }
        return (pair[0], pair[1])
    }

    static func waiting(on fd: Int32) -> Int {
        var count: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        _ = getsockopt(fd, SOL_SOCKET, SO_NREAD, &count, &length)
        return Int(count)
    }

    @Test func aFlushWritesAtMostOneTurnBeforeTheQueueRunsAnythingElse() async throws {
        let (near, far) = try Self.pair()
        defer { close(far) }
        let queue = DispatchQueue(label: "awaaz.remote.test")
        let socket = LineSocket(fd: near, queue: queue)
        defer { socket.close() }
        let line = [UInt8](repeating: UInt8(ascii: "a"), count: 255) + [UInt8(ascii: "\n")]
        let answer = Array(repeating: line, count: 4096)
        queue.suspend()
        socket.write(answer: answer, accepted: { [] }, drained: {})
        let sent = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: Self.waiting(on: far)) }
            queue.resume()
        }
        #expect(sent > 0)
        #expect(sent <= LineSocket.turnLimit + line.count)
    }

    @Test func aReadTakesAtMostOneTurnBeforeTheQueueRunsAnythingElse() async throws {
        let (near, far) = try Self.pair()
        defer { close(far) }
        let line = [UInt8](repeating: UInt8(ascii: "a"), count: 1023) + [UInt8(ascii: "\n")]
        let lines = 1024
        let flood = Array(Array(repeating: line, count: lines).joined())
        let written = flood.withUnsafeBytes { Darwin.write(far, $0.baseAddress, $0.count) }
        try #require(written == flood.count)
        let queue = DispatchQueue(label: "awaaz.remote.test")
        let socket = LineSocket(fd: near, queue: queue)
        defer { socket.close() }
        let received = Count()
        let (probed, probedSink) = AsyncStream.makeStream(of: Int.self)
        socket.start(
            onLine: { _ in
                let first = received.value.withLock { count in
                    count += 1
                    return count == 1
                }
                if first {
                    queue.async { probedSink.yield(received.value.withLock { $0 }) }
                }
            },
            onClose: {})
        let taken = try #require(await probed.first())
        #expect(taken > 0)
        #expect(taken * line.count <= LineSocket.turnLimit + 16 * 1024)
        #expect(taken < lines)
    }
}
