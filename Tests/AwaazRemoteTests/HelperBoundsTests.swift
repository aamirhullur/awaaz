import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite(.timeLimit(.minutes(1))) struct HelperBoundsTests {
        struct Script: AsyncIteratorProtocol {
            let bytes: [UInt8]
            var index = 0

            mutating func next() async throws -> UInt8? {
                guard index < bytes.count else { return nil }
                defer { index += 1 }
                return bytes[index]
            }
        }

        final class Stalled {
            let folder: String
            let path: String
            let listener: Int32

            init() throws {
                folder = try Rig.makeFolder()
                path = folder + "/" + SocketPlace.fileName
                listener = try Posix.streamSocket()
                try Posix.bind(listener, to: path)
                guard listen(listener, 4) == 0 else { throw Posix.failure("listen") }
                Posix.nonBlocking(listener)
            }

            deinit {
                close(listener)
                try? FileManager.default.removeItem(atPath: folder)
            }
        }

        static let guests = (0..<100).map { "Guest Number \($0) Of A Long Call" }

        @Test func anOfferPastTheOutboxIsDroppedAndTheConnectionStays() async throws {
            let stalled = try Stalled()
            let client = try RemoteClient(
                path: stalled.path, heldEvents: RemoteClient.heldEvents, outboxLimit: 64 * 1024)
            defer { client.close() }
            for _ in 0..<300 { client.offer(.meet(.roster(names: Self.guests, code: nil))) }
            let far = accept(stalled.listener, nil, nil)
            try #require(far >= 0)
            defer { close(far) }
            let line = Wire.line(.failed(.off))
            #expect(line.withUnsafeBytes { write(far, $0.baseAddress, $0.count) } == line.count)
            var events = client.events.makeAsyncIterator()
            #expect(try await events.next(isolation: #isolation) == .failed(.off))
        }

        @Test func anAppThatStopsReadingCannotKeepTheHelperAfterLeft() async throws {
            let stalled = try Stalled()
            let roster =
                #"{"type":"roster","names":["#
                + Self.guests.map { "\"\($0)\"" }.joined(separator: ",")
                + "]}"
            var input: [UInt8] = []
            for _ in 0..<40 { input += MeetHost.frame(Array(roster.utf8)) }
            input += MeetHost.frame(Array(#"{"type":"left"}"#.utf8))
            let output = try #require(FileHandle(forWritingAtPath: "/dev/null"))
            let host = MeetHost(
                socket: stalled.path, output: output, drainLimit: .milliseconds(200))
            #expect(await host.run(Script(bytes: input)) == .done)
        }
    }
}
