import AwaazRemote
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AwaazRemote

extension SocketTests {
    @Suite(.timeLimit(.minutes(1))) struct OneRequestTests {
        static func lines(_ count: Int) -> [MeetingLine] {
            (0..<count).map { index in
                MeetingLine(
                    start: Double(index), end: Double(index) + 0.5,
                    track: index.isMultiple(of: 2) ? .you : .them, speaker: "Speaker 1",
                    speakerID: nil, text: String(repeating: "word ", count: 40) + "\(index)",
                    marks: [])
            }
        }

        static func hearing(_ lines: [MeetingLine]) -> FakeHearing {
            FakeHearing { _ in
                var reply = Reply()
                for line in lines { reply.append(.meetingLine(line)) }
                return reply
            }
        }

        static let read = Request.meetings(.show(.last, .lines))

        final class Count: Sendable {
            let value = Mutex(0)
        }

        static func readAll(
            _ connection: Connection
        ) async throws -> (lines: [MeetingLine], end: Event?) {
            var lines: [MeetingLine] = []
            while let event = try await connection.next() {
                guard case .meetingLine(let line) = event else { return (lines, event) }
                lines.append(line)
            }
            return (lines, nil)
        }

        @Test func aTranscribeBehindAReadIsBusyAfterItsDoneAndHoldsNothing() async throws {
            let lines = Self.lines(5_000)
            let rig = try Rig(hearing: Self.hearing(lines))
            let connection = try rig.connect()
            connection.client.send(Self.read)
            connection.transcribe()
            let (received, end) = try await Self.readAll(connection)
            #expect(received == lines)
            #expect(end == .done)
            #expect(try await connection.next() == .failed(.busy))
            connection.client.close()
            let next = try rig.connect()
            next.transcribe()
            let call = try #require(await rig.nextCall())
            call.steps.yield(.finish(Transcript(text: "Hi.", heard: .seconds(1), engine: .apple)))
            #expect(
                try await next.next()
                    == .finished(Transcript(text: "Hi.", heard: .seconds(1), engine: .apple)))
        }

        @Test func aStatusBehindAReadIsAnsweredAfterItsDone() async throws {
            let lines = Self.lines(5_000)
            let rig = try Rig(hearing: Self.hearing(lines))
            let connection = try rig.connect()
            connection.client.send(Self.read)
            connection.client.send(.status)
            let (received, end) = try await Self.readAll(connection)
            #expect(received == lines)
            #expect(end == .done)
            guard case .status = try await connection.next() else {
                Issue.record("expected the status after done")
                return
            }
        }

        @Test func aCancelSentWithTheReadStopsItWithoutItsDone() async throws {
            let rig = try Rig(hearing: Self.hearing(Self.lines(20_000)))
            let connection = try rig.connect()
            connection.client.send(Self.read)
            connection.client.send(.cancel)
            let (received, end) = try await Self.readAll(connection)
            #expect(received.count < 20_000)
            #expect(end == .failed(.cancelled))
            connection.client.send(.status)
            guard case .status = try await connection.next() else {
                Issue.record("the connection should answer after a cancel")
                return
            }
        }

        @Test func aCancelAfterTheFirstLineStopsAFastReadWithoutItsDone() async throws {
            let lines = Self.lines(20_000)
            let rig = try Rig(hearing: Self.hearing(lines))
            let connection = try rig.connect()
            connection.client.send(Self.read)
            guard case .meetingLine = try await connection.next() else {
                Issue.record("expected the read's first line")
                return
            }
            connection.client.send(.cancel)
            let (received, end) = try await Self.readAll(connection)
            #expect(received.count < lines.count - 1)
            #expect(end == .failed(.cancelled))
            guard case .status = try await connection.ask(.status) else {
                Issue.record("the connection should answer after a cancel")
                return
            }
        }

        @Test func aFastLongReadLeavesTheServerFreeForAnotherConnection() async throws {
            let lines = Self.lines(20_000)
            let total =
                lines.reduce(0) { $0 + Wire.line(.meetingLine($1)).count } + Wire.line(.done).count
            let rig = try Rig(hearing: Self.hearing(lines))
            let other = try rig.connect()
            guard case .status = try await other.ask(.status) else {
                Issue.record("expected a status")
                return
            }
            let fd = try Posix.streamSocket()
            defer { close(fd) }
            try Posix.connect(fd, to: rig.path)
            let taken = Count()
            let (arrived, arrivedSink) = AsyncStream.makeStream(of: Int.self)
            Thread {
                var chunk = [UInt8](repeating: 0, count: 1 << 20)
                var seen = 0
                while seen < total {
                    let count = chunk.withUnsafeMutableBytes {
                        Darwin.read(fd, $0.baseAddress, $0.count)
                    }
                    guard count > 0 else { break }
                    seen += count
                    taken.value.withLock { $0 = seen }
                    arrivedSink.yield(seen)
                }
                arrivedSink.finish()
            }.start()
            let request = Wire.line(Self.read)
            _ = request.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            var progress = arrived.makeAsyncIterator()
            _ = await progress.next()
            guard case .status = try await other.ask(.status) else {
                Issue.record("expected a status")
                return
            }
            #expect(taken.value.withLock { $0 } < total * 4 / 5)
            while await progress.next() != nil {}
            #expect(taken.value.withLock { $0 } == total)
        }

        @Test func aCancelAfterTheHandOverKeepsAReplyQueuedBehindTheAnswer() async throws {
            let lines = Self.lines(20_000)
            let rig = try Rig(hearing: Self.hearing(lines))
            let connection = Connection(try RemoteClient(path: rig.path, heldEvents: 8))
            connection.client.send(Self.read)
            guard case .meetingLine = try await connection.next() else {
                Issue.record("expected the read's first line")
                return
            }
            connection.client.send(.status)
            _ = await rig.hearing.statusAsked.first()
            connection.client.send(.cancel)
            let (received, end) = try await Self.readAll(connection)
            #expect(received.count < lines.count - 1)
            #expect(end == .failed(.cancelled))
            guard case .status = try await connection.next() else {
                Issue.record("the status asked before the cancel should be answered")
                return
            }
        }

        @Test func aCancelBeforeTheHandOverDropsTheAnswerAndTheNextReadIsWhole() async throws {
            let lines = Self.lines(2_000)
            let (reached, reachedSink) = AsyncStream.makeStream(of: Void.self)
            let (release, releaseSink) = AsyncStream.makeStream(of: Void.self)
            let rig = try Rig(
                hearing: Self.hearing(lines),
                handing: {
                    reachedSink.yield()
                    _ = await release.first()
                })
            let connection = try rig.connect()
            connection.client.send(Self.read)
            _ = await reached.first()
            connection.client.send(.cancel)
            #expect(try await connection.next() == .failed(.cancelled))
            releaseSink.finish()
            connection.client.send(Self.read)
            let (received, end) = try await Self.readAll(connection)
            #expect(received == lines)
            #expect(end == .done)
            guard case .status = try await connection.ask(.status) else {
                Issue.record("a stray event followed the second read")
                return
            }
        }

        @Test func anAnswerPastTheOutboxLimitClosesTheConnection() async throws {
            let rig = try Rig(hearing: Self.hearing(Self.lines(2_000)), outboxLimit: 64 * 1024)
            let connection = try rig.connect()
            connection.client.send(Self.read)
            let (received, end) = try await Self.readAll(connection)
            #expect(received.isEmpty)
            #expect(end == nil)
        }

        @Test func aClientGoneMidReadLeavesTheServerFree() async throws {
            let lines = Self.lines(20_000)
            let rig = try Rig(hearing: Self.hearing(lines))
            let gone = Connection(try RemoteClient(path: rig.path, heldEvents: 8))
            gone.client.send(Self.read)
            _ = try await gone.next()
            gone.client.close()
            let next = try rig.connect()
            next.client.send(Self.read)
            let (received, end) = try await Self.readAll(next)
            #expect(received == lines)
            #expect(end == .done)
            next.transcribe()
            let call = try #require(await rig.nextCall())
            call.steps.yield(.fail(.cancelled))
            #expect(try await next.next() == .failed(.cancelled))
        }

        @Test func twoClientsReadTheSameLongMeetingAtOnce() async throws {
            let lines = Self.lines(10_000)
            let rig = try Rig(hearing: Self.hearing(lines))
            let first = try rig.connect()
            let second = try rig.connect()
            first.client.send(Self.read)
            second.client.send(Self.read)
            let a = try await Self.readAll(first)
            let b = try await Self.readAll(second)
            #expect(a.lines == lines && a.end == .done)
            #expect(b.lines == lines && b.end == .done)
        }
    }
}
