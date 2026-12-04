import AwaazCore
import AwaazRemote
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@MainActor @Suite struct MeetingReadTests {
    static let id = UUID(uuidString: "E2E00000-0000-4000-9000-0000000000AA")!
    static let priya = MeetingSpeakerRecord(label: 1, name: "Priya*", nameSource: .person)
    static let stored = StoredMeeting(
        meeting: MeetingRecord(
            id: id, startedAt: Date(timeIntervalSince1970: 1_791_000_000),
            endedAt: Date(timeIntervalSince1970: 1_791_000_090), appBundleID: "com.example.parley",
            appName: "Parley", state: .ready, locale: "en_US"),
        speakers: [priya],
        lines: [
            MeetingLineRecord(
                id: 1, track: .call, speakerID: priya.id, start: 2, end: 5, heard: "offline",
                text: "Offline mode ships Monday."),
            MeetingLineRecord(
                id: 2, track: .you, start: 6, end: 9, heard: "then", text: "Then the email leads."),
            MeetingLineRecord(
                id: 3, track: .call, start: 61, end: 64, heard: "lunch",
                text: "Can you send it before lunch?"),
        ],
        names: [], marks: [], bookmarks: [7.5])

    final class World {
        let folder: URL
        let store: TakeStore
        let app: AppState
        let server: RemoteServer<AppHearing>
        let defaults: UserDefaults
        let suite = "awaaz-meeting-read-\(UUID().uuidString)"

        init(answers: Bool) throws {
            folder = URL(filePath: NSTemporaryDirectory()).appending(
                path: "mr-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            try store.restore(MeetingReadTests.stored)
            defaults = UserDefaults(suiteName: suite)!
            var settings = Settings()
            settings.answersOtherApps = answers
            app = AppState(
                offscreen: store, settings: settings, defaults: defaults,
                storeDirectory: folder.appending(path: "store"))
            server = RemoteServer(
                path: folder.appending(path: SocketPlace.fileName).path(percentEncoded: false),
                hearing: AppHearing(app: app))
            try server.start()
        }

        func ask(_ request: MeetingsRequest) async throws -> [Event] {
            let client = try RemoteClient(path: server.path)
            defer { client.close() }
            client.send(.meetings(request))
            var events: [Event] = []
            for try await event in client.events {
                events.append(event)
                switch event {
                case .done, .failed, .rejected: return events
                default: continue
                }
            }
            return events
        }

        isolated deinit {
            server.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test func theMarkdownIsByteForByteWhatThePageCopies() async throws {
        let world = try World(answers: true)
        let page = MeetingsModel()
        page.store = world.store
        page.open(Self.id)
        let copied = try #require(page.markdown)
        let events = try await world.ask(.show(.id(Self.id), .markdown))
        #expect(events.last == .done)
        let text = events.compactMap { event -> String? in
            guard case .text(let piece) = event else { return nil }
            return piece
        }.joined()
        #expect(Array(text.utf8) == Array(copied.utf8))
        #expect(text.contains("**Priya\\***"))
        let last = try await world.ask(.show(.last, .markdown))
        #expect(last == events)
    }

    @Test func theLinesCarryTrackSpeakerAndMark() async throws {
        let world = try World(answers: true)
        let events = try await world.ask(.show(.last, .lines))
        guard case .meeting(let meeting) = events.first else {
            Issue.record("expected the meeting first, got \(events)")
            return
        }
        #expect(meeting.id == Self.id)
        #expect(meeting.title == "Parley call")
        #expect(meeting.minutes == 2)
        #expect(meeting.state == .ready)
        #expect(meeting.lineCount == 3)
        #expect(meeting.people == ["Priya*"])
        #expect(meeting.marks == [7.5])
        let lines = events.compactMap { event -> MeetingLine? in
            guard case .meetingLine(let line) = event else { return nil }
            return line
        }
        #expect(
            lines == [
                MeetingLine(
                    start: 2, end: 5, track: .them, speaker: "Priya*", speakerID: Self.priya.id,
                    text: "Offline mode ships Monday.", marks: []),
                MeetingLine(
                    start: 6, end: 9, track: .you, speaker: "You", speakerID: nil,
                    text: "Then the email leads.", marks: [7.5]),
                MeetingLine(
                    start: 61, end: 64, track: .them, speaker: "Them", speakerID: nil,
                    text: "Can you send it before lunch?", marks: []),
            ])
        #expect(events.last == .done)
    }

    @Test func theListIsNewestFirstWithItsCounts() async throws {
        let world = try World(answers: true)
        var older = Self.stored
        older.meeting.id = UUID()
        older.meeting.startedAt = Self.stored.meeting.startedAt.addingTimeInterval(-86_400)
        older.meeting.endedAt = nil
        older.meeting.state = .interrupted
        older.meeting.title = "Earlier"
        older.speakers = []
        older.lines = older.lines.map { line in
            var line = line
            line.id += 10
            line.speakerID = nil
            return line
        }
        try world.store.restore(older)
        let events = try await world.ask(.list(limit: 5))
        let meetings = events.compactMap { event -> MeetingInfo? in
            guard case .meeting(let meeting) = event else { return nil }
            return meeting
        }
        #expect(meetings.map(\.id) == [Self.id, older.meeting.id])
        #expect(meetings.map(\.title) == ["Parley call", "Earlier"])
        #expect(meetings.map(\.state) == [.ready, .interrupted])
        #expect(meetings.map(\.lineCount) == [3, 3])
        #expect(meetings.map(\.minutes) == [2, 1])
        #expect(meetings.allSatisfy { $0.marks == nil })
        #expect(events.last == .done)
    }

    @Test func aMeetingNotStoredIsNotFound() async throws {
        let world = try World(answers: true)
        #expect(try await world.ask(.show(.id(UUID()), .markdown)) == [.failed(.notFound)])
    }

    @Test func withTheSwitchOffNoMeetingIsRead() async throws {
        let world = try World(answers: false)
        #expect(try await world.ask(.show(.last, .markdown)) == [.failed(.off)])
        #expect(try await world.ask(.list(limit: 5)) == [.failed(.off)])
    }

    @Test func readingChangesNothingInTheStore() async throws {
        let world = try World(answers: true)
        _ = try await world.ask(.show(.last, .lines))
        _ = try await world.ask(.list(limit: 5))
        #expect(try world.store.storedMeeting(id: Self.id) == Self.stored)
    }
}
