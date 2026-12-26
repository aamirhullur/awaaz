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
        var leftovers = Leftovers()
        try await AppClock.freeze(at: Self.now) {
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let fixture = E2EFixture(now: Self.now, calendar: AppClock.calendar)
            if seeded {
                try fixture.seed(into: store, scratch: directory.appending(path: "seed"))
            }
            let model = MeetingsModel(center: NotificationCenter())
            model.store = store
            leftovers = Leftovers(model, store)
            try await body(model, store, fixture)
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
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

    // ADR 0011 D423
    @Test func aRowLeadsWithTheTitleTheCalendarGaveTheCall() async throws {
        try await withMeetings { model, store, _ in
            #expect(model.rows.map(\.title) == [nil, nil, nil], "a call the calendar did not name")
            let titled = try store.titleUntitledMeeting(
                id: E2EFixture.namedMeetingID, "Kestrel weekly sync")
            #expect(titled)
            model.reload()
            #expect(model.rows.map(\.title) == ["Kestrel weekly sync", nil, nil])
            #expect(model.rows.first?.preview == "Hi both, can you hear me all right?")
            #expect(model.rows.first?.appName == "Safari")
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
            #expect(conversation.people.map(\.name) == ["You", "Priya", "Speaker 3"])
            #expect(conversation.people.map(\.name) == ["You", "Priya", "Speaker 3"])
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
            #expect(conversation.people.map(\.name) == ["You", "Them"])
            #expect(
                conversation.turns.map(\.speaker) == [
                    "Them", "You", "Them", "You", "Them", "Them", "You", "Them",
                ])
        }
    }

    // ADR 0011 D361
    @Test func aLongStretchFromThemReadsAsParagraphsEachWithItsTime() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.unsortedMeetingID)
            let conversation = try #require(model.conversation)
            #expect(
                conversation.turns.map { "\($0.speaker) \(MeetingConversation.clock($0.start))" }
                    == [
                        "Them 0:03", "You 0:06", "Them 0:11", "You 0:15", "Them 0:18", "Them 1:03",
                        "You 1:23", "Them 7:50",
                    ])
            #expect(conversation.turns.map(\.lines.count) == [1, 1, 1, 1, 11, 5, 1, 1])
            #expect(conversation.turns.flatMap(\.lines) == conversation.transcript.lines)
            let markdown = try #require(model.markdown)
            let paragraphs = markdown.components(separatedBy: "\n\n")
            #expect(
                paragraphs.filter { $0.hasPrefix("**Them** (") }.map { $0.prefix(16) } == [
                    "**Them** (0:03):", "**Them** (0:11):", "**Them** (0:18):", "**Them** (1:03):",
                    "**Them** (7:50):",
                ])
            let page = conversation.turns.map {
                "**\($0.speaker)** (\(MeetingConversation.clock($0.start))): \($0.text)"
            }
            #expect(
                (paragraphs.suffix(page.count).joined(separator: "\n\n"))
                    == page.joined(separator: "\n\n") + "\n",
                "Copy as Markdown has the page's paragraphs, times and words")
            #expect(
                paragraphs.contains(
                    "**Them** (1:03): Oh, and bring a coat, it gets cold in the garden. Last time everyone was shivering by nine. Now, what was I going to ask you? Oh yes, dessert. Could you make the lemon tart again?"
                ))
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
            // ADR 0017 D53
            #expect(
                MeetingListRow.note(for: .ready, ending: .quiet, after: 46 * 60)
                    == "Recording stopped on its own after 15 minutes with no speech.")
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

    static func twoVoices(in store: TakeStore) throws -> (UUID, MeetingSpeakerRecord) {
        let one = MeetingSpeakerRecord(label: 1)
        let two = MeetingSpeakerRecord(label: 2)
        let meeting = MeetingRecord(
            startedAt: now.addingTimeInterval(-600), endedAt: now.addingTimeInterval(-60),
            appName: "Zoom", state: .ready, locale: "en_US")
        try store.createMeeting(meeting, speakers: [one, two])
        let lines: [(MeetingLineRecord.Track, MeetingSpeakerRecord?, String)] = [
            (.call, two, "Can everyone see my screen?"),
            (.you, nil, "Yes, go ahead."),
            (.call, one, "The numbers are up this week."),
            (.call, two, "Good, then we ship on Monday."),
            (.call, two, "I will write the notes."),
        ]
        for (index, line) in lines.enumerated() {
            try store.appendLine(
                to: meeting.id, track: line.0, speakerID: line.1?.id, start: Double(index * 10),
                end: Double(index * 10 + 9), heard: line.2.lowercased(), text: line.2)
        }
        return (meeting.id, two)
    }

    // ADR 0011 D373
    @Test func renamingAVoiceNamesEveryLineOfItAndTheNameIsKept() async throws {
        try await withMeetings { model, store, _ in
            let (meeting, two) = try Self.twoVoices(in: store)
            model.reload()
            model.open(meeting)
            #expect(model.canRenameOpen)
            let before = try #require(model.conversation)
            #expect(
                before.turns.map(\.speaker) == ["Speaker 2", "You", "Speaker 1", "Speaker 2"])

            model.rename(.speaker(two.id), to: "  Priya ", undo: UndoManager())

            #expect(model.error == nil)
            let after = try #require(model.conversation)
            #expect(after.turns.map(\.speaker) == ["Priya", "You", "Speaker 1", "Priya"])
            #expect(after.people.map(\.name) == ["You", "Speaker 1", "Priya"])
            #expect(
                model.markdown?.contains("**Priya** (0:00): Can everyone see my screen?") == true)
            #expect(
                model.markdown?.contains("**Priya** (0:30): Good, then we ship on Monday.") == true)
            #expect(model.rows.first { $0.id == meeting }?.people == ["Speaker 1", "Priya"])
            let stored = try #require(try store.meeting(id: meeting)?.speakers.last)
            #expect(stored.name == "Priya")
            #expect(stored.nameSource == .person)

            let reopened = MeetingsModel(center: NotificationCenter())
            reopened.store = store
            reopened.open(meeting)
            #expect(reopened.conversation?.turns.first?.speaker == "Priya")
        }
    }

    // ADR 0011 D373
    @Test func undoPutsTheOldNameBackAndRedoNamesItAgain() async throws {
        try await withMeetings { model, store, _ in
            let (meeting, two) = try Self.twoVoices(in: store)
            let original = try #require(try store.meeting(id: meeting))
            model.reload()
            model.open(meeting)
            let undo = UndoManager()
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            model.rename(.speaker(two.id), to: "Priya", undo: undo)
            undo.endUndoGrouping()
            #expect(undo.canUndo)
            #expect(undo.undoActionName == "Rename Speaker")

            undo.undo()
            #expect(model.error == nil)
            #expect(
                model.conversation?.turns.map(\.speaker)
                    == ["Speaker 2", "You", "Speaker 1", "Speaker 2"])
            #expect(try store.meeting(id: meeting) == original)

            #expect(undo.canRedo)
            undo.redo()
            #expect(model.conversation?.turns.first?.speaker == "Priya")
        }
    }

    // ADR 0011 D373
    @Test func youCanBeRenamedAndStillReadAsYou() async throws {
        try await withMeetings { model, store, _ in
            model.open(E2EFixture.namedMeetingID)
            let undo = UndoManager()
            model.rename(.you, to: "Robin", undo: undo)

            let conversation = try #require(model.conversation)
            #expect(
                conversation.turns.map(\.speaker) == [
                    "Robin", "Priya", "Robin", "Speaker 3", "Priya", "Speaker 3", "Robin",
                ])
            #expect(conversation.turns.first?.voice == .you)
            #expect(conversation.people.map(\.name) == ["Robin", "Priya", "Speaker 3"])
            #expect(model.rows.first?.people == ["Priya", "Speaker 3"])
            let you = try #require(try store.meeting(id: E2EFixture.namedMeetingID)?.speakers.first)
            #expect(you.name == "Robin")
            #expect(you.nameSource == .person)

            undo.undo()
            #expect(model.conversation?.turns.first?.speaker == "You")
            #expect(model.conversation?.people.map(\.name) == ["You", "Priya", "Speaker 3"])
        }
    }

    // ADR 0011 D373
    @Test func youAndThemWithNoSpeakerOfTheirOwnCanBeRenamed() async throws {
        try await withMeetings { model, store, _ in
            model.open(E2EFixture.unsortedMeetingID)
            let undo = UndoManager()
            model.rename(.you, to: "Robin", undo: undo)
            model.rename(.them, to: "Mum", undo: undo)

            #expect(model.error == nil)
            let conversation = try #require(model.conversation)
            #expect(
                conversation.turns.map(\.speaker) == [
                    "Mum", "Robin", "Mum", "Robin", "Mum", "Mum", "Robin", "Mum",
                ])
            #expect(conversation.turns[1].voice == .you)
            #expect(conversation.people.map(\.name) == ["Robin", "Mum"])
            #expect(model.rows.first { $0.id == E2EFixture.unsortedMeetingID }?.people == ["Mum"])
            #expect(
                try store.meeting(id: E2EFixture.unsortedMeetingID)?.speakers.map(\.nameSource)
                    == [.person, .person])

            undo.undo()
            undo.undo()
            #expect(
                model.conversation?.turns.map(\.speaker) == [
                    "Them", "You", "Them", "You", "Them", "Them", "You", "Them",
                ])
            #expect(try store.meeting(id: E2EFixture.unsortedMeetingID)?.speakers == [])
        }
    }

    // ADR 0011 D373
    @Test func aNameAnotherVoiceHasShowsBothAsThatName() async throws {
        try await withMeetings { model, _, _ in
            model.open(E2EFixture.namedMeetingID)
            let third = try #require(
                model.conversation?.people.first { $0.name == "Speaker 3" }?.voice)
            model.rename(third, to: "Priya", undo: nil)

            let conversation = try #require(model.conversation)
            #expect(
                conversation.turns.map(\.speaker) == [
                    "You", "Priya", "You", "Priya", "Priya", "Priya", "You",
                ])
            #expect(conversation.people.map(\.name) == ["You", "Priya", "Priya"])
        }
    }

    // ADR 0011 D373
    @Test func aBlankOrUnchangedNameChangesNothing() async throws {
        try await withMeetings { model, store, _ in
            model.open(E2EFixture.namedMeetingID)
            let before = try store.meeting(id: E2EFixture.namedMeetingID)
            let undo = UndoManager()
            let priya = try #require(model.conversation?.people.first { $0.name == "Priya" }?.voice)
            model.rename(priya, to: "  \n", undo: undo)
            model.rename(priya, to: "Priya ", undo: undo)
            model.rename(.you, to: "You", undo: undo)
            #expect(!undo.canUndo)
            #expect(try store.meeting(id: E2EFixture.namedMeetingID) == before)
        }
    }

    // ADR 0011 D374
    @Test func aNameIsKeptAsOneLineOfAtMostEightyCharacters() async throws {
        try await withMeetings { model, store, _ in
            let (meeting, two) = try Self.twoVoices(in: store)
            model.reload()
            model.open(meeting)

            model.rename(.speaker(two.id), to: " Priya\n\tSharma  \r\n", undo: UndoManager())
            #expect(model.conversation?.turns.first?.speaker == "Priya Sharma")
            #expect(try store.meeting(id: meeting)?.speakers.last?.name == "Priya Sharma")

            model.rename(
                .speaker(two.id), to: String(repeating: "Priya Sharma ", count: 10),
                undo: UndoManager())
            let stored = try #require(try store.meeting(id: meeting)?.speakers.last?.name)
            #expect(stored == String(repeating: "Priya Sharma ", count: 6) + "Pr")
            #expect(stored.count == 80)
        }
    }

    // ADR 0011 D363
    @Test func copyAsMarkdownKeepsANameThatLooksLikeMarkup() async throws {
        try await withMeetings { model, store, _ in
            let (meeting, two) = try Self.twoVoices(in: store)
            model.reload()
            model.open(meeting)
            let name = #"*Dev* _ops_ `lead` [team] \o/"#

            model.rename(.speaker(two.id), to: name, undo: UndoManager())

            let markdown = try #require(model.markdown)
            #expect(markdown.contains(#"**\*Dev\* \_ops\_ \`lead\` \[team] \\o/** (0:00)"#))
            let read = try AttributedString(
                markdown: markdown, options: .init(interpretedSyntax: .full))
            let bold = read.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
                .map { String(read[$0.range].characters) }
            #expect(bold == [name, "You", "Speaker 1", name])
            #expect(String(read.characters).contains("With You, Speaker 1, and \(name)."))
        }
    }

    // ADR 0011 D361
    @Test func aLateLineNeverMovesAParagraphTheOpenMeetingAlreadyShows() async throws {
        try await withMeetings { model, store, _ in
            let live = MeetingRecord(startedAt: Self.now, appName: "FaceTime", locale: "en_US")
            try store.createMeeting(live)
            for index in 0..<7 {
                let start = Double(index) * 5.5
                try store.appendLine(
                    to: live.id, track: .call, start: start, end: start + 5,
                    heard: "line \(index + 1)", text: "Line \(index + 1) of the update.")
            }
            try store.appendLine(
                to: live.id, track: .call, start: 39, end: 40.5, heard: "that is all",
                text: "That is all for the build.")
            try store.appendLine(
                to: live.id, track: .call, start: 41, end: 45, heard: "now the notes",
                text: "Now the release notes.")
            model.reload()
            model.open(live.id)
            @MainActor func read(_ model: MeetingsModel) -> [String] {
                model.conversation?.turns.map {
                    "\($0.speaker) \(MeetingConversation.clock($0.start)) \($0.lines.first?.text ?? "")"
                } ?? []
            }
            #expect(
                read(model) == [
                    "Them 0:00 Line 1 of the update.", "Them 0:41 Now the release notes.",
                ])

            try store.appendLine(
                to: live.id, track: .you, start: 38, end: 38.6, heard: "right", text: "Right.")
            model.reload()
            #expect(
                read(model) == [
                    "Them 0:00 Line 1 of the update.", "You 0:38 Right.",
                    "Them 0:39 That is all for the build.", "Them 0:41 Now the release notes.",
                ],
                "the late line splits the paragraph it lands in, and 0:41 still starts one")
            #expect(model.markdown?.contains("**Them** (0:41): Now the release notes.") == true)

            let reopened = MeetingsModel(center: NotificationCenter())
            reopened.store = store
            reopened.open(live.id)
            #expect(
                read(reopened) == [
                    "Them 0:00 Line 1 of the update.", "You 0:38 Right.",
                    "Them 0:39 That is all for the build.",
                ],
                "opened afresh, the meeting reads by time")
        }
    }

    @Test func aMeetingStillRecordingCannotBeRenamed() async throws {
        try await withMeetings { model, store, _ in
            let live = MeetingRecord(startedAt: Self.now, appName: "FaceTime", locale: "en_US")
            try store.createMeeting(live)
            try store.appendLine(
                to: live.id, track: .call, start: 0, end: 1, heard: "hi", text: "Hi")
            model.reload()
            model.open(live.id)
            #expect(!model.canRenameOpen)
            model.rename(.them, to: "Mum", undo: nil)
            #expect(try store.meeting(id: live.id)?.speakers == [])
            #expect(model.conversation?.turns.first?.speaker == "Them")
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

    // ADR 0011 D423
    @Test func theCalendarsTitleReachesTheListAndTheOpenCallBeforeAWordIsSaid() async throws {
        let calendar = FakeCalendar(access: .granted, events: MeetingCalendarTests.around)
        calendar.hold()
        try await MeetingCoordinatorTests().withCall(calendar: calendar) { call in
            let model = MeetingsModel(center: NotificationCenter())
            model.store = call.rig.store
            let following = Task { await model.follow(call.meetings) }
            defer { following.cancel() }
            try await call.start()
            let id = try #require(call.meeting)
            #expect(await eventually { model.rows.first?.id == id })
            model.open(id)
            #expect(model.rows.first?.title == nil)
            #expect(model.conversation?.title == "Call call")
            calendar.release()
            #expect(await eventually { model.rows.first?.title == MeetingCalendarTests.title })
            #expect(model.conversation?.title == MeetingCalendarTests.title)
            #expect(call.lines.isEmpty)
            await call.meetings.stop()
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
            #expect(await eventually { model.rows.first?.preview == call.lines.first?.text })
            call.play(through: 12)
            #expect(await eventually { model.conversation?.transcript.lines.count == 3 })
            #expect(call.heard == ["welcome to awaz", "yes I hear you", "great let us begin"])
            #expect(model.conversation?.turns.map(\.speaker) == ["Them", "You", "Them"])
            #expect(model.conversation?.turns.map(\.text) == call.lines.map(\.text))
            #expect(await eventually { model.rows.first?.preview == call.lines.last?.text })
            await call.meetings.stop()
            #expect(
                await eventually { model.rows.first?.isRecording == false && model.canDeleteOpen })
        }
    }
}
