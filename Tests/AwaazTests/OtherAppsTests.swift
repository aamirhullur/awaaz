import AwaazCore
import AwaazRemote
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazRemote

@MainActor @Suite struct OtherAppsTests {
    final class World {
        let folder: URL
        let app: AppState
        let defaults = TestDefaults()
        let leftovers: Leftovers

        init(may: Set<Access>) throws {
            folder = URL(filePath: NSTemporaryDirectory()).appending(
                path: "oa-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            try store.restore(MeetingReadTests.stored)
            var settings = Settings()
            settings.otherAppsMay = may
            let app = AppState(
                offscreen: store, settings: settings, defaults: defaults,
                storeDirectory: folder.appending(path: "store"), remoteFolder: folder)
            self.app = app
            leftovers = Leftovers(app, app.coordinator, store)
        }

        // ADR 0013 D434
        static func run(may: Set<Access>, _ body: (World) async throws -> Void) async throws {
            let leftovers: Leftovers
            do {
                let world = try World(may: may)
                leftovers = world.leftovers
                try await body(world)
                world.app.remoteDoor?.allowed = []
                await world.settled()
            }
            #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
        }

        var socket: String {
            folder.appending(path: SocketPlace.fileName).path(percentEncoded: false)
        }

        func settled() async {
            await app.remoteDoor?.settled?.value
        }

        func ask(_ request: Request, file: Int32? = nil) async throws -> Event? {
            let client = try RemoteClient(path: socket)
            defer { client.close() }
            client.send(request, file: file)
            for try await event in client.events {
                switch event {
                case .done, .failed, .rejected, .finished, .status: return event
                default: continue
                }
            }
            return nil
        }

        func transcribe() async throws -> Event? {
            let null = open("/dev/null", O_RDONLY)
            defer { close(null) }
            return try await ask(.transcribe(TranscribeRequest()), file: null)
        }

        isolated deinit {
            app.remoteDoor?.allowed = []
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // ADR 0010 D99
    @Test func withEverySwitchOffThereIsNoSocket() async throws {
        try await World.run(may: []) { world in
            await world.settled()
            #expect(!FileManager.default.fileExists(atPath: world.socket))
            #expect(throws: RemoteError.notRunning) { try RemoteClient(path: world.socket) }
            world.app.settings.otherAppsMay = [.readTakes]
            await world.settled()
            let listed = try await world.ask(.meetings(.list(limit: 5)))
            #expect(listed == .done)
            world.app.settings.otherAppsMay = []
            await world.settled()
            #expect(!FileManager.default.fileExists(atPath: world.socket))
        }
    }

    // ADR 0015 D18
    @Test func eachKindIsServedOnlyBehindItsOwnSwitch() async throws {
        try await World.run(may: [.hearFiles]) { world in
            await world.settled()
            let listedOff = try await world.ask(.meetings(.list(limit: 5)))
            #expect(listedOff == .failed(.off))
            let shownOff = try await world.ask(.meetings(.show(.last, .markdown)))
            #expect(shownOff == .failed(.off))
            world.app.settings.otherAppsMay = [.readTakes]
            await world.settled()
            let listed = try await world.ask(.meetings(.list(limit: 5)))
            #expect(listed == .done)
            let heard = try await world.transcribe()
            #expect(heard == .failed(.off))
        }
    }

    // ADR 0010 D105
    @Test func recentRequestsKeepWhatWasAskedNewestFirstAndNoContent() async throws {
        try await World.run(may: [.readTakes]) { world in
            await world.settled()
            #expect(world.app.recentRequests.entries.isEmpty)
            _ = try await world.ask(.meetings(.list(limit: 5)))
            _ = try await world.ask(.meetings(.show(.id(MeetingReadTests.id), .markdown)))
            _ = try await world.transcribe()
            _ = try await world.ask(.status)
            let entries = world.app.recentRequests.entries
            #expect(entries.map(\.what) == [.hearFile, .readMeeting, .listMeetings])
            #expect(entries.map(\.refused) == [true, false, false])
            #expect(entries.map(\.access) == [.hearFiles, .readTakes, .readTakes])
            #expect(entries.map(\.summary) == ["Hear a file", "Read a meeting", "List meetings"])
            #expect(
                OtherAppsSettings.spoken(entries[0]).contains(
                    "refused because Hear audio files was off"))
            let me = ProcessInfo.processInfo.processName
            #expect(entries.allSatisfy { $0.caller.map(me.hasPrefix) == true })
            #expect(zip(entries, entries.dropFirst()).allSatisfy { $0.at >= $1.at })
            let shown = Mirror(reflecting: entries[1]).children.map { "\($0.value)" }.joined()
            #expect(!shown.contains(MeetingReadTests.id.uuidString))
            #expect(!shown.contains("Parley"))
            #expect(!shown.contains("Offline mode"))
        }
    }

    // ADR 0010 D105
    @Test func recentRequestsKeepTheNewestTwenty() async throws {
        try await World.run(may: [.readTakes]) { world in
            await world.settled()
            for _ in 0..<(RecentRequests.limit + 5) {
                _ = try await world.ask(.meetings(.list(limit: 1)))
            }
            _ = try await world.transcribe()
            let entries = world.app.recentRequests.entries
            #expect(entries.count == RecentRequests.limit)
            #expect(entries.first?.what == .hearFile)
            #expect(entries.first?.refused == true)
            #expect(entries.dropFirst().allSatisfy { $0.what == .listMeetings && !$0.refused })
            #expect(entries.map(\.id) == entries.map(\.id).sorted(by: >))
        }
    }
}
