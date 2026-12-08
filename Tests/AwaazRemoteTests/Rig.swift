import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import AwaazRemote

final class Rig {
    let folder: String
    let path: String
    let hearing: FakeHearing
    let server: RemoteServer<FakeHearing>
    private var calls: AsyncStream<FakeHearing.Call>.Iterator

    static func makeFolder() throws -> String {
        var template = Array((NSTemporaryDirectory() + "ar-XXXXXX").utf8CString)
        let made = template.withUnsafeMutableBufferPointer { mkdtemp($0.baseAddress) }
        guard made != nil else { throw RemoteError.system(call: "mkdtemp", errno: errno) }
        return String(
            decoding: template.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    init(
        hearing: FakeHearing = FakeHearing(), user: uid_t = geteuid(),
        outboxLimit: Int = LineSocket.outboxLimit, meetBacklog: Int = 1024, meetBudget: Int = 4096,
        handing: @escaping @Sendable () async -> Void = {}
    ) throws {
        folder = try Self.makeFolder()
        path = folder + "/" + SocketPlace.fileName
        self.hearing = hearing
        server = RemoteServer(
            path: path, hearing: hearing, user: user, outboxLimit: outboxLimit,
            meetBacklog: meetBacklog, meetBudget: meetBudget, handing: handing)
        calls = hearing.calls.makeAsyncIterator()
        try server.start()
    }

    func nextCall() async -> FakeHearing.Call? {
        await calls.next(isolation: #isolation)
    }

    func connect() throws -> Connection {
        Connection(try RemoteClient(path: path))
    }

    deinit {
        server.stop()
        try? FileManager.default.removeItem(atPath: folder)
    }
}

final class Connection {
    let client: RemoteClient
    private var events: RemoteClient.Events.AsyncIterator

    init(_ client: RemoteClient) {
        self.client = client
        events = client.events.makeAsyncIterator()
    }

    func next() async throws -> Event? {
        try await events.next(isolation: #isolation)
    }

    func ask(_ request: Request) async throws -> Event? {
        client.send(request)
        return try await next()
    }

    func transcribe(_ request: TranscribeRequest = TranscribeRequest(), file: Int32? = nil) {
        guard let file else {
            let null = open("/dev/null", O_RDONLY)
            defer { close(null) }
            return client.send(.transcribe(request), file: null)
        }
        client.send(.transcribe(request), file: file)
    }

    func askTranscribe(_ request: TranscribeRequest = TranscribeRequest()) async throws -> Event? {
        transcribe(request)
        return try await next()
    }
}
