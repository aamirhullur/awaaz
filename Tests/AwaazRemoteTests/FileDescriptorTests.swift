import AwaazRemote
import Darwin
import Dispatch
import Foundation
import Testing

@testable import AwaazRemote

extension SocketTests {
    @Suite struct FileDescriptorTests {
        enum Ending: CaseIterable {
            case finish, fail, cancel, disconnect
        }

        let heard = Transcript(text: "Hello.", heard: .seconds(1), engine: .parakeet)

        func pipe() throws -> (read: Int32, write: Int32) {
            var ends: [Int32] = [0, 0]
            guard Darwin.pipe(&ends) == 0 else {
                throw RemoteError.system(call: "pipe", errno: errno)
            }
            return (ends[0], ends[1])
        }

        func closedEverywhere(_ read: Int32) async -> Bool {
            defer { close(read) }
            return await Task.detached {
                var byte: UInt8 = 0
                return Darwin.read(read, &byte, 1) == 0
            }.value
        }

        func file(_ text: String) throws -> (path: String, fd: Int32) {
            let path = NSTemporaryDirectory() + "awaaz-remote-\(UUID().uuidString)"
            try Data(text.utf8).write(to: URL(filePath: path))
            return (path, open(path, O_RDONLY | O_CLOEXEC))
        }

        @Test func aTranscribeWithoutAFileIsRefused() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            #expect(
                try await connection.ask(.transcribe(TranscribeRequest())) == .rejected(.noFile))
            #expect(try await connection.ask(.status) == .status(rig.hearing.report))
        }

        @Test func theServerHearsTheFileItWasSentNeverAPathItWasTold() async throws {
            let rig = try Rig()
            let sent = try file("the sent file")
            let named = try file("a file the client named")
            defer {
                close(sent.fd)
                close(named.fd)
                unlink(sent.path)
                unlink(named.path)
            }
            let connection = try rig.connect()
            let line = #"{"v":1,"type":"transcribe","path":"\#(named.path)"}"#
            connection.client.send(line: Array(line.utf8) + [10], file: sent.fd)
            let call = try #require(await rig.nextCall())
            #expect(call.content == Array("the sent file".utf8))
            call.steps.yield(.finish(heard))
            #expect(try await connection.next() == .finished(heard))
        }

        @Test(arguments: Ending.allCases)
        func theFileIsClosedWhenTheRequestEnds(ending: Ending) async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            let ends = try pipe()
            connection.transcribe(file: ends.write)
            close(ends.write)
            let call = try #require(await rig.nextCall())
            switch ending {
            case .finish: call.steps.yield(.finish(heard))
            case .fail: call.steps.yield(.fail(.unsupportedAudio))
            case .cancel: connection.client.send(.cancel)
            case .disconnect: connection.client.close()
            }
            #expect(await closedEverywhere(ends.read))
        }

        // ADR 0013 D394
        @Test func aFileSentWithAnythingButATranscribeIsClosed() async throws {
            let answers = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(statusGate: answers))
            let connection = try rig.connect()
            let requests: [(line: [UInt8], reply: Event?)] = [
                (Wire.line(.status), .status(rig.hearing.report)),
                (Array("not json\n".utf8), .rejected(.unreadableLine)),
                (Wire.line(.cancel), nil),
            ]
            for request in requests {
                let ends = try pipe()
                connection.client.send(line: request.line, file: ends.write)
                close(ends.write)
                #expect(await closedEverywhere(ends.read))
                answers.open()
                if let reply = request.reply { #expect(try await connection.next() == reply) }
            }
            #expect(try await connection.ask(.status) == .status(rig.hearing.report))
        }

        @Test func aBusyTranscribesFileIsClosed() async throws {
            let rig = try Rig()
            let first = try rig.connect()
            first.transcribe()
            let call = try #require(await rig.nextCall())
            let second = try rig.connect()
            let ends = try pipe()
            second.transcribe(file: ends.write)
            close(ends.write)
            #expect(try await second.next() == .failed(.busy))
            #expect(await closedEverywhere(ends.read))
            call.steps.yield(.finish(heard))
        }

        @Test(.timeLimit(.minutes(1)))
        func filesThatPileUpWithoutALineCloseTheConnection() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            var reads: [Int32] = []
            for _ in 0...LineSocket.filesPerRead {
                let ends = try pipe()
                connection.client.send(line: Array("x".utf8), file: ends.write)
                close(ends.write)
                reads.append(ends.read)
            }
            #expect(try await connection.next() == nil)
            for read in reads { #expect(await closedEverywhere(read)) }
        }

        @Test func aFileWrittenToAClosedSocketIsClosed() throws {
            var pair: [Int32] = [0, 0]
            try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
            defer { close(pair[1]) }
            let queue = DispatchQueue(label: "awaaz.remote.test")
            let socket = LineSocket(fd: pair[0], queue: queue)
            socket.close()
            let ends = try pipe()
            defer { close(ends.read) }
            socket.write(Wire.line(.status), file: ends.write)
            close(ends.write)
            queue.sync {}
            Posix.nonBlocking(ends.read)
            var byte: UInt8 = 0
            #expect(Darwin.read(ends.read, &byte, 1) == 0)
        }

        @Test func aFileWhoseLineNeverEndsIsClosedWhenTheClientGoes() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            let ends = try pipe()
            connection.client.send(line: Array("{\"v\":1".utf8), file: ends.write)
            close(ends.write)
            connection.client.close()
            #expect(await closedEverywhere(ends.read))
        }
    }
}
