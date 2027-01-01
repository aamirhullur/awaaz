import AwaazCore
import AwaazRemote
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazRemote
@testable import AwaazStore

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
        let defaults = TestDefaults()
        let leftovers: Leftovers

        init(may: Set<Access> = [.readTakes]) throws {
            folder = URL(filePath: NSTemporaryDirectory()).appending(
                path: "mr-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            self.store = store
            try store.restore(MeetingReadTests.stored)
            var settings = Settings()
            settings.otherAppsMay = may
            let app = AppState(
                offscreen: store, settings: settings, defaults: defaults,
                storeDirectory: folder.appending(path: "store"))
            self.app = app
            leftovers = Leftovers(app, app.coordinator, store)
            server = RemoteServer(
                path: folder.appending(path: SocketPlace.fileName).path(percentEncoded: false),
                hearing: AppHearing(app: app))
            try server.start()
        }

        // ADR 0013 D434
        static func run(
            may: Set<Access> = [.readTakes], _ body: (World) async throws -> Void
        ) async throws {
            let leftovers: Leftovers
            do {
                let world = try World(may: may)
                leftovers = world.leftovers
                try await body(world)
            }
            #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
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
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test func theMarkdownIsByteForByteWhatThePageCopies() async throws {
        try await World.run { world in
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
    }

    @Test func theLinesCarryTrackSpeakerAndMark() async throws {
        try await World.run { world in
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
    }

    @Test func theListIsNewestFirstWithItsCounts() async throws {
        try await World.run { world in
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
    }

    @Test func aMeetingNotStoredIsNotFound() async throws {
        try await World.run { world in
            let events = try await world.ask(.show(.id(UUID()), .markdown))
            #expect(events == [.failed(.notFound)])
        }
    }

    @Test func withTheSwitchOffNoMeetingIsRead() async throws {
        try await World.run(may: [.hearFiles]) { world in
            let shown = try await world.ask(.show(.last, .markdown))
            #expect(shown == [.failed(.off)])
            let listed = try await world.ask(.list(limit: 5))
            #expect(listed == [.failed(.off)])
        }
    }

    @Test func readingChangesNothingInTheStore() async throws {
        try await World.run { world in
            _ = try await world.ask(.show(.last, .lines))
            _ = try await world.ask(.list(limit: 5))
            #expect(try world.store.storedMeeting(id: Self.id) == Self.stored)
        }
    }

    static func meeting(seconds: Int, every step: Int) -> StoredMeeting {
        let speakers = (1...3).map { MeetingSpeakerRecord(label: $0, name: "Speaker \($0)") }
        let lines = stride(from: 0, to: seconds, by: step).enumerated().map { index, start in
            MeetingLineRecord(
                id: Int64(index + 1), track: index.isMultiple(of: 3) ? .you : .call,
                speakerID: index.isMultiple(of: 3) ? nil : speakers[index % 3].id,
                start: Double(start), end: Double(start) + Double(step) - 0.5,
                heard: "heard",
                text:
                    "We should ship the beta on the twentieth once signing is done, then tell support."
            )
        }
        return StoredMeeting(
            meeting: MeetingRecord(
                id: UUID(), startedAt: Date(timeIntervalSince1970: 1_791_000_000),
                endedAt: Date(timeIntervalSince1970: 1_791_000_000 + Double(seconds)),
                appName: "Parley", state: .ready, locale: "en_US"),
            speakers: speakers, lines: lines, names: [], marks: [],
            bookmarks: [60, 3_600, 7_200])
    }

    static func bytes(_ reply: Reply) -> Int {
        (reply.events + [.done]).map { Wire.line($0).count }.reduce(0, +)
    }

    @Test func aThreeHourMeetingAnswersFarUnderTheOutboxLimit() throws {
        let long = Self.meeting(seconds: 3 * 3_600, every: 4)
        let transcript = MeetingTranscript(
            meeting: long.meeting, speakers: long.speakers, lines: long.lines)
        let lines = Self.bytes(MeetingReply.show(transcript, marks: long.bookmarks, as: .lines))
        let markdown = Self.bytes(MeetingReply.show(transcript, marks: [], as: .markdown))
        let limit = 8 * 1024 * 1024
        #expect(lines < limit / 4, "\(lines) bytes as lines")
        #expect(markdown < limit / 4, "\(markdown) bytes as Markdown")
    }

    @Test func listAndShowNameTheSamePeople() async throws {
        try await World.run { world in
            var named = Self.stored
            let you = MeetingSpeakerRecord(label: 2, name: "Me", nameSource: .you)
            named.meeting.id = UUID()
            named.meeting.startedAt = Self.stored.meeting.startedAt.addingTimeInterval(60)
            named.speakers = [MeetingSpeakerRecord(label: 1, name: "Ana"), you]
            named.lines = [
                MeetingLineRecord(
                    id: 101, track: .you, speakerID: you.id, start: 1, end: 2, heard: "hi",
                    text: "Hi."),
                MeetingLineRecord(
                    id: 102, track: .call, speakerID: named.speakers[0].id, start: 3, end: 4,
                    heard: "hello", text: "Hello."),
                MeetingLineRecord(
                    id: 103, track: .call, start: 5, end: 6, heard: "who", text: "Who else?"),
            ]
            named.bookmarks = []
            try world.store.restore(named)
            let listed = try await world.ask(.list(limit: 1))
            let shown = try await world.ask(.show(.last, .lines))
            guard case .meeting(let fromList) = listed.first,
                case .meeting(let fromShow) = shown.first
            else {
                Issue.record("expected meetings, got \(listed) and \(shown)")
                return
            }
            #expect(fromList.people == ["Ana"])
            #expect(fromShow.people == fromList.people)
        }
    }
}
