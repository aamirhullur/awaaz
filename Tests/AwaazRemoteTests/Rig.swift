import AwaazRemote
import Darwin
import Foundation
import Testing

final class Rig {
    let folder: String
    let path: String
    let hearing: FakeHearing
    let server: RemoteServer<FakeHearing>
    private var calls: AsyncStream<FakeHearing.Call>.Iterator

    init(hearing: FakeHearing = FakeHearing(), user: uid_t = geteuid()) throws {
        var template = Array((NSTemporaryDirectory() + "ar-XXXXXX").utf8CString)
        let made = template.withUnsafeMutableBufferPointer { mkdtemp($0.baseAddress) }
        guard made != nil else { throw RemoteError.system(call: "mkdtemp", errno: errno) }
        folder = String(
            decoding: template.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        path = folder + "/" + SocketPlace.fileName
        self.hearing = hearing
        server = RemoteServer(path: path, hearing: hearing, user: user)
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
    private var events: AsyncThrowingStream<Event, any Error>.Iterator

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
}
