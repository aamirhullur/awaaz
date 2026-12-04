import AwaazCore
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@MainActor @Suite struct MeetingsModelTests {
    static let now: Date = {
        let components = DateComponents(year: 2026, month: 10, day: 6, hour: 18, minute: 30)
        return Calendar.current.date(from: components) ?? .distantPast
    }()

    func withMeetings(
        seeded: Bool = true, _ body: (MeetingsModel, TakeStore, E2EFixture) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-meetings-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(
            directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
        try await AppClock.freeze(at: Self.now) {
            let fixture = E2EFixture(now: Self.now, calendar: AppClock.calendar)
            if seeded {
                try fixture.seed(into: store, scratch: directory.appending(path: "seed"))
            }
            let model = MeetingsModel(center: NotificationCenter())
            model.store = store
            try await body(model, store, fixture)
        }
    }

    @Test func meetingsAreListedByDayNewestFirst() async throws {
        try await withMeetings { model, _, _ in
            #expect(model.sections.map(\.title) == ["Today", "Yesterday", "Saturday, October 3"])
            #expect(
                model.rows.map(\.id) == [
                    E2EFixture.namedMeetingID, E2EFixture.unsortedMeetingID,
                    E2EFixture.interruptedMeetingID,
                ])
            let named = try #require(model.rows.first)
            #expect(
                named.time
                    == Self.now.addingTimeInterval(-4.5 * 3600).formatted(
                        date: .omitted, time: .shortened))
            #expect(named.appName == "Safari")
            #expect(named.durationLabel == "24 min")
            #expect(named.preview == "Hi both, can you hear me all right?")
            #expect(named.people == ["Priya", "Speaker 3"])
            #expect(model.rows.last?.state == .interrupted)
            #expect(model.rows.last?.durationLabel == "5 min")
        }
    }

    @Test func noMeetingsLeavesAnEmptyList() async throws {
        try await withMeetings(seeded: false) { model, _, _ in
            #expect(!model.hasMeetings)
            #expect(model.sections.isEmpty)
        }
    }

    @Test func anOpenMeetingReadsWhoSaidWhatAndWhen() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.namedMeetingID)
            let conversation = try #require(model.conversation)
            #expect(conversation.title == "Safari call")
            #expect(conversation.people == ["You", "Priya", "Speaker 3"])
            #expect(conversation.peopleList == "You, Priya, and Speaker 3")
            #expect(
                conversation.turns.map(\.speaker) == [
                    "You", "Priya", "You", "Speaker 3", "Priya", "Speaker 3", "You",
                ])
            #expect(
                conversation.turns.map { MeetingConversation.clock($0.start) } == [
                    "0:04", "0:08", "1:12", "3:26", "5:31", "12:36", "23:40",
                ])
            #expect(
                conversation.turns[2].text
                    == "Yes. I think we can ship the beta on the twentieth. The installer still needs signing, though."
            )
            #expect(conversation.transcript.lines.count == 8)
        }
    }

    @Test func callLinesWithNoSortedVoiceAreThem() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.unsortedMeetingID)
            let conversation = try #require(model.conversation)
            #expect(conversation.people == ["You", "Them"])
            #expect(conversation.turns.map(\.speaker) == ["Them", "You", "Them", "You", "Them"])
        }
    }

    @Test func anInterruptedMeetingSaysSoAndKeepsItsLines() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.interruptedMeetingID)
            let conversation = try #require(model.conversation)
            #expect(conversation.transcript.meeting.state == .interrupted)
            #expect(conversation.turns.count == 3)
            #expect(conversation.note == "awaaz stopped 5 min in. The lines before that are kept.")
            #expect(
                model.markdown?.contains(
                    "_awaaz stopped 5 min in. The lines before that are kept._")
                    == true)
            #expect(
                MeetingListRow.note(for: .interrupted, after: 0)
                    == "awaaz stopped before a line was heard.")
            #expect(MeetingListRow.note(for: .ready, after: 60) == nil)
        }
    }

    // ADR 0011 D362
    @Test func searchFindsTheLineAndShowsItInTheMeeting() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.namedMeetingID)
            model.query = "SIGNING"
            #expect(model.isSearching)
            #expect(model.found.map(\.speaker) == ["You", "Speaker 3"])
            #expect(
                model.found.map(\.text) == [
                    "The installer still needs signing, though.",
                    "I can take the signing work this week.",
                ])
            #expect(
                model.found.map { MeetingConversation.clock($0.start) } == ["1:12", "3:26"],
                "each line shows the time of the turn that holds it")
            let line = try #require(model.found.first?.lines.first?.id)
            model.reveal(line)
            #expect(model.query.isEmpty)
            #expect(model.revealed == line)
            #expect(model.scrollRequest == model.conversation?.turns[2].id)
            model.query = "zebra"
            #expect(model.found.isEmpty)
            #expect(model.revealed == nil)
        }
    }

    // ADR 0011 D362
    @Test func searchIgnoresAccentsAsTheHighlightDoes() async throws {
        try await withMeetings(seeded: false) { model, store, _ in
            let meeting = MeetingRecord(
                startedAt: Self.now, endedAt: Self.now.addingTimeInterval(60), appName: "Zoom",
                state: .ready, locale: "en_US")
            try store.createMeeting(meeting)
            try store.appendLine(
                to: meeting.id, track: .call, start: 1, end: 3, heard: "Jos\u{E9} said",
                text: "Jos\u{E9} will send the r\u{E9}sum\u{E9}.")
            model.reload()
            model.open(meeting.id)
            model.query = "jose"
            #expect(model.found.map(\.text) == ["Jos\u{E9} will send the r\u{E9}sum\u{E9}."])
            model.query = "RESUME"
            #expect(model.found.count == 1)
        }
    }

    @Test func openingAnotherMeetingClearsTheSearch() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.namedMeetingID)
            model.query = "signing"
            model.open(E2EFixture.unsortedMeetingID)
            #expect(model.query.isEmpty)
            #expect(model.found.isEmpty)
            model.close()
            #expect(model.openID == nil)
            #expect(model.conversation == nil)
        }
    }

    // ADR 0011 D363
    @Test func markdownReadsAsAHeadingAndOneParagraphPerTurn() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.namedMeetingID)
            let markdown = try #require(model.markdown)
            let paragraphs = markdown.components(separatedBy: "\n\n")
            #expect(paragraphs.first == "# Safari call")
            let when = Self.now.addingTimeInterval(-4.5 * 3600).formatted(
                .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
            #expect(paragraphs[1] == "\(when), 24 min. With You, Priya, and Speaker 3.")
            #expect(
                Array(paragraphs.dropFirst(2)) == [
                    "**You** (0:04): Hi both, can you hear me all right?",
                    "**Priya** (0:08): Loud and clear. Shall we start with the release date?",
                    "**You** (1:12): Yes. I think we can ship the beta on the twentieth. The installer still needs signing, though.",
                    "**Speaker 3** (3:26): I can take the signing work this week.",
                    "**Priya** (5:31): Great. Then the twentieth it is.",
                    "**Speaker 3** (12:36): Should we send the notes to the whole team?",
                    "**You** (23:40): Yes, I will write them up after this call.\n",
                ])
            let read = try AttributedString(
                markdown: markdown, options: .init(interpretedSyntax: .full))
            let heading = read.runs.first { run in
                run.presentationIntent?.components.contains { $0.kind == .header(level: 1) }
                    == true
            }
            #expect(heading.map { String(read[$0.range].characters) } == "Safari call")
            let bold = read.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
                .map { String(read[$0.range].characters) }
            #expect(bold == ["You", "Priya", "You", "Speaker 3", "Priya", "Speaker 3", "You"])
            #expect(!String(read.characters).contains("**"))
        }
    }

    // ADR 0011 D365
    @Test func aDeletedMeetingIsGoneAndUndoBringsItBack() async throws {
        try await withMeetings { model, store, _ in
            model.open(E2EFixture.namedMeetingID)
            let before = try #require(model.conversation)
            let stored = try #require(try store.storedMeeting(id: E2EFixture.namedMeetingID))
            let undo = UndoManager()
            model.deleteOpen(undo: undo)
            #expect(model.openID == nil)
            #expect(!model.rows.contains { $0.id == E2EFixture.namedMeetingID })
            #expect(try store.meeting(id: E2EFixture.namedMeetingID) == nil)
            #expect(undo.canUndo)
            #expect(undo.undoActionName == "Delete Meeting")
            undo.undo()
            #expect(model.error == nil)
            #expect(model.openID == E2EFixture.namedMeetingID)
            #expect(model.conversation == before)
            #expect(model.rows.first?.id == E2EFixture.namedMeetingID)
            #expect(try store.storedMeeting(id: E2EFixture.namedMeetingID) == stored)
        }
    }

    @Test func aMeetingStillRecordingCannotBeDeleted() async throws {
        try await withMeetings { model, store, _ in
            let live = MeetingRecord(startedAt: Self.now, appName: "FaceTime", locale: "en_US")
            try store.createMeeting(live)
            model.reload()
            model.open(live.id)
            #expect(!model.canDeleteOpen)
            #expect(model.delete(live.id) == nil)
            #expect(try store.meeting(id: live.id) != nil)
            model.open(E2EFixture.unsortedMeetingID)
            #expect(model.canDeleteOpen)
        }
    }

    @Test func theRouteOpensAGoneMeetingAsTheList() async throws {
        try await withMeetings { model, _, _ in
            model.open(UUID())
            #expect(model.openID == nil)
            #expect(model.conversation == nil)
            #expect(model.hasMeetings)
        }
    }

    // ADR 0011 D367
    @Test func aCallBeingRecordedSitsAtTheTopAndItsLinesArriveAsTheyAreHeard() async throws {
        try await MeetingCoordinatorTests().withCall { call in
            let model = MeetingsModel(center: NotificationCenter())
            model.store = call.rig.store
            let following = Task { await model.follow(call.meetings) }
            defer { following.cancel() }
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.you.pause(3)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(2)
            call.them.pause(1)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            try await call.start()
            let id = try #require(call.meeting)
            #expect(await eventually { model.rows.first?.id == id })
            #expect(model.rows.first?.isRecording == true)
            #expect(model.sections.first?.rows.first?.id == id)
            model.open(id)
            #expect(model.conversation?.turns.isEmpty == true)
            #expect(!model.canDeleteOpen)
            call.play(through: 4)
            #expect(await eventually { model.conversation?.turns.count == 1 })
            #expect(call.heard == ["welcome to awaz"])
            #expect(model.conversation?.turns.first?.text == call.lines.first?.text)
            #expect(model.rows.first?.preview == call.lines.first?.text)
            call.play(through: 12)
            #expect(await eventually { model.conversation?.transcript.lines.count == 3 })
            #expect(call.heard == ["welcome to awaz", "yes I hear you", "great let us begin"])
            #expect(model.conversation?.turns.map(\.speaker) == ["Them", "You", "Them"])
            #expect(model.conversation?.turns.map(\.text) == call.lines.map(\.text))
            #expect(model.rows.first?.preview == call.lines.last?.text)
            await call.meetings.stop()
            #expect(await eventually { model.rows.first?.isRecording == false })
            #expect(model.canDeleteOpen)
        }
    }
}
