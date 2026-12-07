import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import Awaaz

@MainActor @Suite struct RemoteDoorTests {
    @Test func openingListensForTheAppAndClosingRemovesTheSocket() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(
            path: "rd-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = NSTemporaryDirectory() + "awaaz-remote-door-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppState(offscreen: nil, defaults: defaults, storeDirectory: folder)
        let door = RemoteDoor(folder: folder, hearing: AppHearing(app: app))
        let socket = folder.appending(path: SocketPlace.fileName).path(percentEncoded: false)
        door.isOpen = true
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
        door.isOpen = false
        await door.settled?.value
        #expect(!FileManager.default.fileExists(atPath: socket))
        #expect(throws: RemoteError.notRunning) { try RemoteClient(path: socket) }
    }
}
