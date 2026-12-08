import Darwin
import Dispatch
import Testing

@testable import AwaazRemote

@Suite(.timeLimit(.minutes(1))) struct CancelAnswerTests {
    static let snug: Int32 = 8 * 1024

    static func pair() throws -> (near: Int32, far: Int32) {
        var pair: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        var size = snug
        let length = socklen_t(MemoryLayout<Int32>.size)
        for (end, option) in [
            (pair[0], SO_SNDBUF), (pair[0], SO_RCVBUF), (pair[1], SO_SNDBUF), (pair[1], SO_RCVBUF),
        ] {
            try #require(setsockopt(end, SOL_SOCKET, option, &size, length) == 0)
        }
        return (pair[0], pair[1])
    }

    static func line(_ text: String) -> [UInt8] { Array((text + "\n").utf8) }

    static func readLines(from fd: Int32, until last: String) -> [String] {
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while !bytes.reversed().starts(with: line(last).reversed()) {
            let count = chunk.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            guard count > 0 else { break }
            bytes += chunk[..<count]
        }
        return String(decoding: bytes, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    // ADR 0015 D20
    @Test func aCancelDropsTheAnswersLinesAlreadyInTheOutboxEvenItsEnd() async throws {
        let (near, far) = try Self.pair()
        defer { close(far) }
        let queue = DispatchQueue(label: "awaaz.remote.test")
        let socket = LineSocket(fd: near, queue: queue)
        defer { socket.close() }
        let piece = String(repeating: "a", count: 1023)
        let answer = Array(repeating: Self.line(piece), count: 40) + [Self.line("done")]
        let size = answer.reduce(0) { $0 + $1.count }
        try #require(size < LineSocket.feedLowWater)
        socket.write(answer: answer, accepted: { [] }, drained: {})
        let sent = await withCheckedContinuation { continuation in
            queue.async {
                socket.cancelAnswer(with: Self.line("off"))
                continuation.resume(returning: TurnLimitTests.waiting(on: far))
            }
        }
        try #require(sent < size)
        socket.write(Self.line("after"))
        let lines = Self.readLines(from: far, until: "after")
        #expect(!lines.contains("done"))
        #expect(lines.suffix(2) == ["off", "after"])
        #expect(lines.dropLast(2).allSatisfy { $0 == piece })
        #expect(lines.count - 2 < 40)
    }
}
