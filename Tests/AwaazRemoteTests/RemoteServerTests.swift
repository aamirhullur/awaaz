import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import AwaazRemote

extension SocketTests {
    @Suite struct RemoteServerTests {
        let heard = Transcript(text: "Hello world.", heard: .milliseconds(2500), engine: .parakeet)

        @Test func statusReportsTheApp() async throws {
            let rig = try Rig()
            let event = try await rig.connect().ask(.status)
            #expect(event == .status(rig.hearing.report))
        }

        @Test func aLiveTranscribeSendsUpdatesThenFinishes() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            let request = TranscribeRequest(
                path: "/tmp/a b.wav", locale: "en-US", shaped: false, live: true)
            connection.client.send(.transcribe(request))
            let call = try #require(await rig.nextCall())
            #expect(call.request == request)
            let first = TranscriptUpdate(committed: "", tentative: "hel")
            let second = TranscriptUpdate(committed: "Hello", tentative: " wor")
            call.steps.yield(.update(first))
            call.steps.yield(.update(second))
            call.steps.yield(.finish(heard))
            #expect(try await connection.next() == .update(first))
            #expect(try await connection.next() == .update(second))
            #expect(try await connection.next() == .finished(heard))
        }

        @Test func aTranscribeThatIsNotLiveSendsNoUpdates() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            connection.client.send(.transcribe(TranscribeRequest(path: "/tmp/a.wav")))
            let call = try #require(await rig.nextCall())
            call.steps.yield(.update(TranscriptUpdate(committed: "Hello", tentative: "")))
            call.steps.yield(.finish(heard))
            #expect(try await connection.next() == .finished(heard))
        }

        @Test func aSecondRequestIsBusyUntilTheFirstEnds() async throws {
            let rig = try Rig()
            let first = try rig.connect()
            let second = try rig.connect()
            first.client.send(.transcribe(TranscribeRequest(path: "/tmp/a.wav")))
            let call = try #require(await rig.nextCall())
            #expect(
                try await second.ask(.transcribe(TranscribeRequest(path: "/tmp/b.wav")))
                    == .failed(.busy))
            #expect(
                try await first.ask(.transcribe(TranscribeRequest(path: "/tmp/c.wav")))
                    == .failed(.busy))
            call.steps.yield(.fail(.unsupportedAudio))
            #expect(try await first.next() == .failed(.unsupportedAudio))
            second.client.send(.transcribe(TranscribeRequest(path: "/tmp/b.wav")))
            let next = try #require(await rig.nextCall())
            #expect(next.request.path == "/tmp/b.wav")
            next.steps.yield(.finish(heard))
            #expect(try await second.next() == .finished(heard))
        }

        @Test func cancelStopsTheRequest() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            connection.client.send(.transcribe(TranscribeRequest(path: "/tmp/a.wav")))
            let call = try #require(await rig.nextCall())
            #expect(try await connection.ask(.cancel) == .failed(.cancelled))
            #expect(await call.ending.first() == .failed(.cancelled))
        }

        @Test func closingTheConnectionCancelsTheRequest() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            connection.client.send(.transcribe(TranscribeRequest(path: "/tmp/a.wav")))
            let call = try #require(await rig.nextCall())
            connection.client.close()
            #expect(await call.ending.first() == .failed(.cancelled))
        }

        @Test func aBadLineIsRejectedAndTheConnectionStillWorks() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            connection.client.send(line: Array("not json\n".utf8))
            #expect(try await connection.next() == .rejected(.unreadableLine))
            connection.client.send(
                line: Array(#"{"v":1,"type":"transcribe","path":"a.wav"}"#.utf8) + [10])
            #expect(try await connection.next() == .rejected(.unreadableLine))
            connection.client.send(
                line: [UInt8](repeating: UInt8(ascii: "x"), count: 70_000) + [10])
            #expect(try await connection.next() == .rejected(.lineTooLong))
            #expect(try await connection.ask(.status) == .status(rig.hearing.report))
        }

        @Test func aPeerOnANewerProtocolIsToldSo() async throws {
            let rig = try Rig()
            let connection = try rig.connect()
            connection.client.send(
                line: Array(#"{"v":2,"type":"listen","source":"mic"}"#.utf8) + [10])
            #expect(try await connection.next() == .rejected(.newerProtocol))
        }

        @Test func aPeerRunByAnotherUserIsRefused() async throws {
            let rig = try Rig(user: geteuid() + 1)
            let connection = try rig.connect()
            #expect(try await connection.ask(.status) == nil)
        }

        @Test func theSocketIsOnlyForItsOwner() throws {
            let rig = try Rig()
            var info = stat()
            #expect(stat(rig.path, &info) == 0)
            #expect(info.st_mode & S_IFMT == S_IFSOCK)
            #expect(info.st_mode & 0o777 == 0o600)
            #expect(info.st_uid == geteuid())
        }

        @Test func twoServersRacingForOnePathLeaveOneListening() async throws {
            let rig = try Rig()
            rig.server.stop()
            let contenders = (0..<8).map { _ in RemoteServer(path: rig.path, hearing: rig.hearing) }
            let results = await withTaskGroup(of: Result<Int, RemoteError>.self) { group in
                for (index, server) in contenders.enumerated() {
                    group.addTask {
                        do throws(RemoteError) {
                            try server.start()
                            return .success(index)
                        } catch {
                            return .failure(error)
                        }
                    }
                }
                return await group.reduce(into: []) { $0.append($1) }
            }
            let winners = results.compactMap { try? $0.get() }
            #expect(winners.count == 1)
            #expect(results.filter { $0 == .failure(.alreadyRunning) }.count == 7)
            let winner = try #require(winners.first)
            for (index, server) in contenders.enumerated() where index != winner { server.stop() }
            #expect(try await rig.connect().ask(.status) == .status(rig.hearing.report))
            contenders[winner].stop()
            contenders[winner].stop()
            #expect(!FileManager.default.fileExists(atPath: rig.path))
            #expect(throws: RemoteError.notRunning) { try RemoteClient(path: rig.path) }
        }

        @Test func aStaleSocketFileIsReplaced() async throws {
            let rig = try Rig()
            rig.server.stop()
            let stale = try Posix.streamSocket()
            try Posix.bind(stale, to: rig.path)
            close(stale)
            #expect(throws: RemoteError.notRunning) { try RemoteClient(path: rig.path) }
            let server = RemoteServer(path: rig.path, hearing: rig.hearing)
            try server.start()
            defer { server.stop() }
            #expect(try await rig.connect().ask(.status) == .status(rig.hearing.report))
        }

        @Test func aPathTooLongForASocketIsRefused() {
            let server = RemoteServer(
                path: "/tmp/" + String(repeating: "a", count: 120), hearing: FakeHearing())
            #expect(throws: RemoteError.pathTooLong) { try server.start() }
        }
    }
}
