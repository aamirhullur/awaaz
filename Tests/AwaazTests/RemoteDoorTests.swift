import AwaazCore
import AwaazRemote
import AwaazTestSupport
import Darwin
import Foundation
import Testing

@testable import Awaaz

// ADR 0013 D354
@MainActor @Suite struct RemoteDoorTests {
    nonisolated final class HeldHearing: RemoteHearing {
        let started: AsyncStream<Void>
        private let startedSink: AsyncStream<Void>.Continuation

        init() {
            (started, startedSink) = AsyncStream.makeStream(of: Void.self)
        }

        func status() async -> RemoteStatus {
            RemoteStatus(appVersion: "1.0", english: .ready, takeRunning: false)
        }

        func allows(_ ask: Ask) async -> Bool { true }

        func meet(_ signal: MeetSignal, call: Int) async {}

        func meetings(_ request: MeetingsRequest) async throws(TranscribeFailure) -> Reply {
            Reply()
        }

        func transcribe(
            _ request: TranscribeRequest, audio: Int32,
            updates: @escaping @Sendable (TranscriptUpdate) -> Void
        ) async throws(TranscribeFailure) -> Transcript {
            startedSink.yield()
            let (forever, _) = AsyncStream.makeStream(of: Void.self)
            for await _ in forever {}
            throw .cancelled
        }
    }

    // ADR 0015 D20
    @Test func turningHearOffStopsARunningTranscribeAndKeepsTheSocketForReads() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(
            path: "rd-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let hearing = HeldHearing()
        let door = RemoteDoor(folder: folder, hearing: hearing)
        defer { door.allowed = [] }
        door.allowed = [.hearFiles, .readTakes]
        await door.settled?.value
        let client = try RemoteClient(path: door.path)
        defer { client.close() }
        let null = open("/dev/null", O_RDONLY)
        defer { close(null) }
        client.send(.transcribe(TranscribeRequest()), file: null)
        for await _ in hearing.started { break }
        door.allowed = [.readTakes]
        var events = client.events.makeAsyncIterator()
        #expect(try await events.next(isolation: #isolation) == .failed(.off))
        await door.settled?.value
        client.send(.status)
        guard case .status = try await events.next(isolation: #isolation) else {
            Issue.record("the socket should stay open for reads")
            return
        }
    }

    @Test func openingListensForTheAppAndClosingRemovesTheSocket() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(
            path: "rd-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = TestDefaults()
        let leftovers: Leftovers
        do {
            let app = AppState(offscreen: nil, defaults: defaults, storeDirectory: folder)
            leftovers = Leftovers(app, app.coordinator)
            let door = RemoteDoor(folder: folder, hearing: AppHearing(app: app))
            let socket = folder.appending(path: SocketPlace.fileName).path(percentEncoded: false)
            door.allowed = [.hearFiles]
            await door.settled?.value
            var info = stat()
            #expect(lstat(socket, &info) == 0)
            #expect(info.st_mode & S_IFMT == S_IFSOCK)
            #expect(info.st_mode & 0o777 == 0o600)
            #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "tmp").path()))
            let client = try RemoteClient(path: socket)
            client.send(.status)
            var events = client.events.makeAsyncIterator()
            let event = try await events.next(isolation: #isolation)
            guard case .status(let status) = event else {
                Issue.record("expected a status, got \(String(describing: event))")
                return
            }
            #expect(!status.takeRunning)
            client.close()
            door.allowed = []
            await door.settled?.value
            #expect(!FileManager.default.fileExists(atPath: socket))
            #expect(throws: RemoteError.notRunning) { try RemoteClient(path: socket) }
        }
        // ADR 0013 D434
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    // ADR 0010 D107
    @Test func anAppWithItsOwnDoorIsGoneOnceItIs() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(
            path: "rd-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let leftovers: Leftovers
        do {
            let app = AppState(
                offscreen: nil, settings: Settings(otherAppsMay: [.readTakes]),
                defaults: TestDefaults(), storeDirectory: folder, remoteFolder: folder)
            let door = try #require(app.remoteDoor)
            leftovers = Leftovers(app, app.coordinator, door)
            await door.settled?.value
            let client = try RemoteClient(path: door.path)
            defer { client.close() }
            client.send(.status)
            var events = client.events.makeAsyncIterator()
            let event = try await events.next(isolation: #isolation)
            guard case .status = event else {
                Issue.record("expected a status, got \(String(describing: event))")
                return
            }
            app.settings.otherAppsMay = []
            await door.settled?.value
        }
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }
}
