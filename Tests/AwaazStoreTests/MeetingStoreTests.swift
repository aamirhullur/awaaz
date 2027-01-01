import AwaazCore
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

@Suite struct MeetingStoreTests {
    static let day = Date(timeIntervalSinceReferenceDate: 780_000_000)

    static func meeting(
        startedAt: Date = day, state: MeetingRecord.State = .recording, title: String? = "Standup"
    ) -> MeetingRecord {
        MeetingRecord(
            startedAt: startedAt, title: title, appBundleID: "company.thebrowser.Browser",
            appName: "Arvia", state: state, locale: "en-US")
    }

    private func withStore(_ body: (TakeStore) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            try body(TakeStore(directory: directory, custody: InMemoryKeyCustody()))
        }
    }

    private func count(_ table: String, in store: TakeStore) throws -> Int {
        try store.queue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
        }
    }

    private static let meetingTables = [
        "meeting_bookmarks", "meeting_lines", "meeting_marks", "meeting_names", "meeting_speakers",
        "meetings",
    ]

    @Test func migratesAVersionElevenStoreAndKeepsEveryTake() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let takes = (0..<3).map { index in
                TakeRecord(
                    startedAt: Self.day.addingTimeInterval(Double(index) * 60),
                    durationMs: 1000 + index, rawText: "um take \(index)",
                    finalText: "Take \(index).", mode: .dictate, appName: "Notes")
            }
            do {
                let queue = try DatabaseQueue(
                    path: directory.appending(path: TakeStore.databaseName).path(
                        percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v11")
                try queue.write { db in
                    for take in takes {
                        let row = try TakeRow(take, createdAt: Self.day)
                        try db.execute(
                            sql: """
                                INSERT INTO takes (id, startedAt, durationMs, mode, rawText,
                                finalText, appBundleID, appName, windowTitle, audioPath, receipt,
                                createdAt, levels, liveText, microphone, microphoneTransport,
                                bridgedMs, dictionaryChanges, landing)
                                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                                """,
                            arguments: [
                                row.id, row.startedAt, row.durationMs, row.mode, row.rawText,
                                row.finalText, row.appBundleID, row.appName, row.windowTitle,
                                row.audioPath, row.receipt, row.createdAt, row.levels,
                                row.liveText, row.microphone, row.microphoneTransport,
                                row.bridgedMs, row.dictionaryChanges, row.landing,
                            ])
                    }
                    try db.execute(
                        sql: "INSERT INTO vocabulary_words (word) VALUES (?)",
                        arguments: ["Awaaz"])
                }
                let tables = try queue.read { db in
                    try Self.meetingTables.filter { try db.tableExists($0) }
                }
                #expect(tables.isEmpty)
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            #expect(try store.takes(limit: 10) == takes.reversed())
            #expect(try store.vocabulary().words == ["Awaaz"])
            let tables = try store.queue.read { db in
                try Self.meetingTables.filter { try db.tableExists($0) }
            }
            #expect(tables == Self.meetingTables)
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            #expect(try store.meeting(id: meeting.id)?.meeting == meeting)
        }
    }

    @Test func bookmarksMigratePreserveSpeakingMarksAndFollowMeetingDeletion() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let old = Self.meeting(state: .ready)
            do {
                let queue = try DatabaseQueue(
                    path: directory.appending(path: TakeStore.databaseName).path(
                        percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v12")
                try queue.write { db in
                    try db.execute(
                        sql: """
                            INSERT INTO meetings (id, startedAt, endedAt, title, appBundleID,
                            appName, state, locale) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                            """,
                        arguments: [
                            old.id.uuidString, old.startedAt.timeIntervalSinceReferenceDate,
                            old.endedAt?.timeIntervalSinceReferenceDate, old.title,
                            old.appBundleID, old.appName, old.state.rawValue, old.locale,
                        ])
                    try db.execute(
                        sql: "INSERT INTO meeting_marks VALUES (?, ?, ?, ?)",
                        arguments: [old.id.uuidString, "Priya", 2.0, 4.0])
                    #expect(try !db.tableExists("meeting_bookmarks"))
                }
            }
            let custody = InMemoryKeyCustody(key: key)
            do {
                let store = try TakeStore(directory: directory, custody: custody)
                #expect(try store.bookmarks(of: old.id).isEmpty)
                #expect(
                    try store.queue.read { try TakeStore.speakingMarks(of: old.id, $0) } == [
                        SpeakingMark(name: "Priya", start: 2, end: 4)
                    ])
                try store.addBookmark(at: 62, to: old.id)
                try store.addBookmark(at: 12.5, to: old.id)
            }
            let reopened = try TakeStore(directory: directory, custody: custody)
            #expect(try reopened.bookmarks(of: old.id) == [12.5, 62])
            #expect(try reopened.storedMeeting(id: old.id)?.bookmarks == [12.5, 62])
            let single = Self.meeting(state: .ready)
            let all = Self.meeting(startedAt: Self.day.addingTimeInterval(100), state: .ready)
            for meeting in [single, all] {
                try reopened.createMeeting(meeting)
                try reopened.addBookmark(at: 0, to: meeting.id)
            }
            try reopened.deleteMeeting(id: single.id)
            #expect(try reopened.bookmarks(of: single.id).isEmpty)
            #expect(try reopened.deleteMeetings(startedBefore: Self.day.addingTimeInterval(1)) == 1)
            #expect(try reopened.bookmarks(of: old.id).isEmpty)
            try reopened.deleteHistory()
            #expect(try count("meeting_bookmarks", in: reopened) == 0)
        }
    }

    @Test func aMeetingReadsBackWithItsSpeakersAndLinesInTimeOrder() throws {
        try withStore { store in
            let you = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you)
            let meeting = Self.meeting()
            try store.createMeeting(meeting, speakers: [you])
            let words = [
                MeetingWord(text: "hello", start: 1.25, end: 1.5),
                MeetingWord(text: "there", start: 1.5, end: 1.875),
            ]
            let mine = try store.appendLine(
                to: meeting.id, track: .you, speakerID: you.id, start: 1.25, end: 1.875,
                heard: "hello there", text: "Hello there.", words: words)
            let theirs = try store.appendLine(
                to: meeting.id, track: .call, start: 0.5, end: 1.1, heard: "hi", text: "Hi.")
            #expect(mine != theirs)

            let read = try #require(try store.meeting(id: meeting.id))
            #expect(read.meeting == meeting)
            #expect(read.speakers == [you])
            #expect(
                read.lines == [
                    MeetingLineRecord(
                        id: theirs, track: .call, start: 0.5, end: 1.1, heard: "hi", text: "Hi."),
                    MeetingLineRecord(
                        id: mine, track: .you, speakerID: you.id, start: 1.25, end: 1.875,
                        heard: "hello there", text: "Hello there.", words: words),
                ])
            #expect(try store.meeting(id: UUID()) == nil)
        }
    }

    @Test func wordTimesAreKeptToTheMillisecond() throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "a", text: "A",
                words: [MeetingWord(text: "a", start: 0.080_000_000_000_000_02, end: 0.123_4)])
            let line = try #require(try store.meeting(id: meeting.id)?.lines.first)
            #expect(line.words == [MeetingWord(text: "a", start: 0.08, end: 0.123)])
            let stored = try store.queue.read { db in
                try Data.fetchOne(db, sql: "SELECT words FROM meeting_lines")
            }
            #expect(stored.map { String(decoding: $0, as: UTF8.self) } == #"["a",80,123]"#)
        }
    }

    @Test func aWordTimeThatIsNotANumberStoresNothing() throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            #expect(throws: EncodingError.self) {
                try store.appendLine(
                    to: meeting.id, track: .call, start: 0, end: 1, heard: "a", text: "A",
                    words: [MeetingWord(text: "a", start: .nan, end: 1)])
            }
            #expect(try count("meeting_lines", in: store) == 0)
        }
    }

    @Test func aLineNeedsItsMeetingAndOneOfThatMeetingsSpeakers() throws {
        try withStore { store in
            let first = Self.meeting()
            let other = MeetingSpeakerRecord(label: 1)
            try store.createMeeting(first)
            try store.createMeeting(Self.meeting(), speakers: [other])
            let missing = UUID()
            #expect(throws: TakeStoreError.meetingNotFound(missing)) {
                try store.appendLine(
                    to: missing, track: .call, start: 0, end: 1, heard: "a", text: "A")
            }
            #expect(throws: TakeStoreError.speakerNotFound(other.id)) {
                try store.appendLine(
                    to: first.id, track: .call, speakerID: other.id, start: 0, end: 1,
                    heard: "a", text: "A")
            }
            #expect(try count("meeting_lines", in: store) == 0)
        }
    }

    @Test func aFixReplacesTheTextKeepsWhatWasHeardAndMarksTheLineEdited() throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            let id = try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 2, heard: "talk to fethan",
                text: "Talk to Fethan.")
            try store.updateLine(id: id, text: "Talk to Fetan.")
            let line = try #require(try store.meeting(id: meeting.id)?.lines.first)
            #expect(line.text == "Talk to Fetan.")
            #expect(line.heard == "talk to fethan")
            #expect(line.edited)
            #expect(throws: TakeStoreError.lineNotFound(id + 1)) {
                try store.updateLine(id: id + 1, text: "x")
            }
        }
    }

    // ADR 0007 D113
    @Test func aTitleFillsOnlyAnUntitledMeeting() throws {
        try withStore { store in
            let untitled = Self.meeting(title: nil)
            let typed = Self.meeting(title: "Pricing, my notes")
            try store.createMeeting(untitled)
            try store.createMeeting(typed)
            #expect(try store.titleUntitledMeeting(id: untitled.id, "Kestrel standup"))
            #expect(try store.meeting(id: untitled.id)?.meeting.title == "Kestrel standup")
            #expect(try !store.titleUntitledMeeting(id: untitled.id, "Later event"))
            #expect(try store.meeting(id: untitled.id)?.meeting.title == "Kestrel standup")
            #expect(try !store.titleUntitledMeeting(id: typed.id, "Kestrel standup"))
            #expect(try store.meeting(id: typed.id)?.meeting.title == "Pricing, my notes")
            let missing = UUID()
            #expect(throws: TakeStoreError.meetingNotFound(missing)) {
                try store.titleUntitledMeeting(id: missing, "Kestrel standup")
            }
        }
    }

    @Test func aMeetingMovesThroughItsStatesAndEnds() throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            let end = Self.day.addingTimeInterval(1800)
            try store.endMeeting(id: meeting.id, at: end, state: .sorting)
            var read = try #require(try store.meeting(id: meeting.id)?.meeting)
            #expect(read.endedAt == end)
            #expect(read.state == .sorting)
            try store.completeUnsortedMeeting(meeting.id)
            read = try #require(try store.meeting(id: meeting.id)?.meeting)
            #expect(read.state == .ready)
            #expect(read.endedAt == end)
            #expect(try store.meetingRecord(id: meeting.id) == read)
            let missing = UUID()
            #expect(try store.meetingRecord(id: missing) == nil)
            #expect(throws: TakeStoreError.meetingNotFound(missing)) {
                try store.endMeeting(id: missing, at: end, state: .ready)
            }
        }
    }

    // ADR 0007 D115
    @Test func aMeetingKeepsWhyItEndedOnItsOwn() throws {
        try withStore { store in
            let quiet = Self.meeting()
            let stopped = Self.meeting()
            try store.createMeeting(quiet)
            try store.createMeeting(stopped)
            let end = Self.day.addingTimeInterval(1800)
            try store.endMeeting(id: quiet.id, at: end, state: .sorting, ending: .quiet)
            try store.completeUnsortedMeeting(quiet.id)
            try store.endMeeting(id: stopped.id, at: end, state: .ready)
            #expect(try store.meetingRecord(id: quiet.id)?.ending == .quiet)
            #expect(try store.meetingRecord(id: quiet.id)?.state == .ready)
            #expect(try store.meetingRecord(id: stopped.id)?.ending == nil)
        }
    }

    // ADR 0007 D115
    @Test func anEndingThisBuildDoesNotKnowReadsAsNoReason() throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            let end = Self.day.addingTimeInterval(1800)
            try store.endMeeting(id: meeting.id, at: end, state: .ready, ending: .quiet)
            try store.queue.write { db in
                try db.execute(
                    sql: "UPDATE meetings SET ending = 'overtime' WHERE id = ?",
                    arguments: [meeting.id.uuidString])
            }
            #expect(try store.meetingRecord(id: meeting.id)?.ending == nil)
            #expect(try store.meeting(id: meeting.id)?.meeting.ending == nil)
            #expect(try store.meetings(limit: 10).map(\.meeting.id) == [meeting.id])
        }
    }

    @Test func theListIsNewestFirstInPagesWithLengthLinesAndSpeakers() throws {
        try withStore { store in
            let ended = Self.meeting(startedAt: Self.day, state: .ready)
            let open = Self.meeting(startedAt: Self.day.addingTimeInterval(3600))
            let empty = Self.meeting(startedAt: Self.day.addingTimeInterval(7200))
            let speakers = [
                MeetingSpeakerRecord(label: 2, name: "Priya", nameSource: .meet),
                MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you),
            ]
            try store.createMeeting(ended, speakers: speakers)
            try store.createMeeting(open)
            try store.createMeeting(empty)
            for start in [0.0, 10, 20] {
                try store.appendLine(
                    to: ended.id, track: .call, start: start, end: start + 5, heard: "a",
                    text: "A")
                try store.appendLine(
                    to: open.id, track: .you, start: start, end: start + 7, heard: "b", text: "B")
            }
            try store.endMeeting(
                id: ended.id, at: Self.day.addingTimeInterval(1500), state: .ready)

            let all = try store.meetings(limit: 10)
            #expect(all.map(\.meeting.id) == [empty.id, open.id, ended.id])
            #expect(all.map(\.lineCount) == [0, 3, 3])
            #expect(all.map(\.duration) == [0, 27, 1500])
            #expect(all.map(\.firstLine) == [nil, "B", "A"])
            #expect(all.map(\.lastLine) == [nil, "B", "A"])
            #expect(all[2].speakers.map(\.name) == ["Robin", "Priya"])
            #expect(all[0].speakers.isEmpty)

            let first = try store.meetings(limit: 2)
            #expect(first.map(\.meeting.id) == [empty.id, open.id])
            let next = try store.meetings(limit: 2, before: open.startedAt)
            #expect(next.map(\.meeting.id) == [ended.id])
        }
    }

    @Test(arguments: [Double.infinity, 1e20, -1e20])
    func rejectsTimesThatCannotBeExported(seconds: Double) throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            let unrepresentable = Date(timeIntervalSinceReferenceDate: seconds)
            #expect(throws: TakeStoreError.invalidMeetingTime) {
                try store.createMeeting(Self.meeting(startedAt: unrepresentable))
            }
            var ended = Self.meeting()
            ended.endedAt = unrepresentable
            #expect(throws: TakeStoreError.invalidMeetingTime) {
                try store.createMeeting(ended)
            }
            #expect(throws: TakeStoreError.invalidMeetingTime) {
                try store.endMeeting(id: meeting.id, at: unrepresentable, state: .ready)
            }
            #expect(throws: TakeStoreError.invalidMeetingTime) {
                try store.appendLine(
                    to: meeting.id, track: .call, start: 0, end: .infinity, heard: "a", text: "A")
            }
            #expect(throws: TakeStoreError.invalidMeetingTime) {
                try store.addSpeakingMarks(
                    [SpeakingMark(name: "Priya", start: 0, end: .infinity)], to: meeting.id)
            }
            #expect(try store.meeting(id: meeting.id)?.meeting == meeting)
            #expect(try store.meeting(id: meeting.id)?.lines.isEmpty == true)
            #expect(
                try store.queue.read { try TakeStore.speakingMarks(of: meeting.id, $0) }.isEmpty)
        }
    }

    @Test func anUnnamedSpeakerHasNoNameSource() throws {
        try withStore { store in
            let meeting = Self.meeting()
            let speaker = MeetingSpeakerRecord(label: 1, nameSource: .you)
            try store.createMeeting(meeting, speakers: [speaker])
            let created = try #require(try store.meeting(id: meeting.id)?.speakers.first)
            #expect(created.nameSource == nil)

            try store.replaceSpeakers(of: meeting.id, with: [speaker], lines: [:])
            let replaced = try #require(try store.meeting(id: meeting.id)?.speakers.first)
            #expect(replaced.nameSource == nil)
        }
    }

    @Test func meetingPagesDoNotSkipEqualStartTimes() throws {
        try withStore { store in
            for _ in 0..<2 {
                let meeting = Self.meeting(startedAt: Self.day)
                try store.createMeeting(meeting)
                try store.appendLine(
                    to: meeting.id, track: .call, start: 0, end: 1, heard: "hello", text: "Hello.")
            }

            let first = try #require(try store.meetings(limit: 1).first?.meeting)
            let searched = try #require(
                try store.meetings(matching: "hello", limit: 1, before: .distantFuture).first?
                    .meeting)
            #expect(first.id == searched.id)
            try store.deleteMeeting(id: first.id)
            let next = try #require(
                try store.meetings(limit: 1, before: first.startedAt, beforeID: first.id).first)
            let nextSearch = try #require(
                try store.meetings(
                    matching: "hello", limit: 1, before: first.startedAt, beforeID: first.id
                ).first)
            #expect(next.meeting.id != first.id)
            #expect(nextSearch.meeting.id == next.meeting.id)
        }
    }

    @Test func searchFindsTextOrHeardWordsAndKeepsOnlyTheLinesThatMatch() throws {
        try withStore { store in
            let older = Self.meeting(startedAt: Self.day)
            let newer = Self.meeting(startedAt: Self.day.addingTimeInterval(3600))
            let none = Self.meeting(startedAt: Self.day.addingTimeInterval(7200))
            let you = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you)
            try store.createMeeting(older)
            try store.createMeeting(newer, speakers: [you])
            try store.createMeeting(none)
            let hit = try store.appendLine(
                to: older.id, track: .call, start: 3, end: 4, heard: "the roadmap",
                text: "The Roadmap.")
            try store.appendLine(
                to: older.id, track: .call, start: 1, end: 2, heard: "hello", text: "Hello.")
            let heardOnly = try store.appendLine(
                to: newer.id, track: .you, speakerID: you.id, start: 9, end: 10,
                heard: "road map review", text: "Roadmap review.")
            let shaped = try store.appendLine(
                to: newer.id, track: .call, start: 2, end: 3, heard: "a", text: "On the ROADMAP")
            try store.appendLine(
                to: none.id, track: .call, start: 0, end: 1, heard: "nothing", text: "Nothing.")

            let found = try store.meetings(
                matching: "roadmap", limit: 10, before: .distantFuture)
            #expect(found.map(\.meeting.id) == [newer.id, older.id])
            #expect(found[0].lines.map(\.id) == [shaped, heardOnly])
            #expect(found[0].speakers == [you])
            #expect(found[1].lines.map(\.id) == [hit])
            #expect(
                try store.meetings(matching: "road map", limit: 10, before: .distantFuture)
                    .map(\.meeting.id) == [newer.id])
            #expect(
                try store.meetings(matching: "roadmap", limit: 1, before: newer.startedAt)
                    .map(\.meeting.id) == [older.id])
            #expect(
                try store.meetings(matching: "%", limit: 10, before: .distantFuture).isEmpty)
        }
    }

    @Test func rosterNamesAndSpeakingMarksAreKeptPerMeeting() throws {
        try withStore { store in
            let meeting = Self.meeting()
            let other = Self.meeting()
            try store.createMeeting(meeting)
            try store.createMeeting(other)
            try store.addMeetingNames(
                [
                    MeetingName(name: "Priya", source: .invite),
                    MeetingName(name: "Fetan", source: .meet),
                ],
                to: meeting.id)
            try store.addMeetingNames([MeetingName(name: "Priya", source: .meet)], to: meeting.id)
            try store.addMeetingNames([MeetingName(name: "Sam", source: .meet)], to: other.id)
            #expect(
                try store.queue.read { try TakeStore.meetingNames(of: meeting.id, $0) } == [
                    MeetingName(name: "Fetan", source: .meet),
                    MeetingName(name: "Priya", source: .invite),
                ])
            let marks = [
                SpeakingMark(name: "Priya", start: 12, end: 20),
                SpeakingMark(name: "Fetan", start: 3, end: 9.5),
            ]
            try store.addSpeakingMarks(marks, to: meeting.id)
            #expect(
                try store.queue.read { try TakeStore.speakingMarks(of: meeting.id, $0) }
                    == marks.reversed())
            #expect(try store.queue.read { try TakeStore.speakingMarks(of: other.id, $0) }.isEmpty)
            let missing = UUID()
            #expect(throws: TakeStoreError.meetingNotFound(missing)) {
                try store.addMeetingNames([MeetingName(name: "X", source: .meet)], to: missing)
            }
            #expect(throws: TakeStoreError.meetingNotFound(missing)) {
                try store.addSpeakingMarks(marks, to: missing)
            }
        }
    }

    @Test func theSpeakerPassReplacesTheSpeakersAndPointsTheLinesAtThem() throws {
        try withStore { store in
            let you = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you)
            let meeting = Self.meeting(state: .sorting)
            try store.createMeeting(meeting, speakers: [you])
            let mine = try store.appendLine(
                to: meeting.id, track: .you, speakerID: you.id, start: 0, end: 1, heard: "a",
                text: "A")
            let first = try store.appendLine(
                to: meeting.id, track: .call, start: 1, end: 2, heard: "b", text: "B")
            let second = try store.appendLine(
                to: meeting.id, track: .call, start: 2, end: 3, heard: "c", text: "C")
            let unsorted = try store.appendLine(
                to: meeting.id, track: .call, start: 3, end: 4, heard: "d", text: "D")

            let priya = MeetingSpeakerRecord(label: 2, name: "Priya", nameSource: .meet)
            let stranger = MeetingSpeakerRecord(label: 3)
            try store.replaceSpeakers(
                of: meeting.id, with: [you, priya, stranger],
                lines: [mine: you.id, first: priya.id, second: stranger.id])

            let read = try #require(try store.meeting(id: meeting.id))
            #expect(read.speakers == [you, priya, stranger])
            #expect(
                Dictionary(uniqueKeysWithValues: read.lines.map { ($0.id, $0.speakerID) }) == [
                    mine: you.id, first: priya.id, second: stranger.id, unsorted: nil,
                ])
        }
    }

    @Test func aFailedSpeakerPassLeavesTheOldSpeakersAndLines() throws {
        try withStore { store in
            let you = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you)
            let caller = MeetingSpeakerRecord(label: 2)
            let meeting = Self.meeting(state: .sorting)
            let other = Self.meeting()
            try store.createMeeting(meeting, speakers: [you, caller])
            try store.createMeeting(other)
            let mine = try store.appendLine(
                to: meeting.id, track: .you, speakerID: you.id, start: 0, end: 1, heard: "a",
                text: "A")
            let theirs = try store.appendLine(
                to: meeting.id, track: .call, speakerID: caller.id, start: 1, end: 2, heard: "b",
                text: "B")
            let elsewhere = try store.appendLine(
                to: other.id, track: .call, start: 0, end: 1, heard: "c", text: "C")
            let before = try #require(try store.meeting(id: meeting.id))

            let priya = MeetingSpeakerRecord(label: 2, name: "Priya", nameSource: .meet)
            #expect(throws: TakeStoreError.lineNotFound(elsewhere)) {
                try store.replaceSpeakers(
                    of: meeting.id, with: [you, priya],
                    lines: [mine: you.id, theirs: priya.id, elsewhere: priya.id])
            }
            #expect(try store.meeting(id: meeting.id) == before)

            #expect(throws: DatabaseError.self) {
                try store.replaceSpeakers(
                    of: meeting.id, with: [you, priya, MeetingSpeakerRecord(label: 2)],
                    lines: [theirs: priya.id])
            }
            #expect(try store.meeting(id: meeting.id) == before)

            let unknown = UUID()
            #expect(throws: TakeStoreError.speakerNotFound(unknown)) {
                try store.replaceSpeakers(of: meeting.id, with: [you], lines: [theirs: unknown])
            }
            #expect(try store.meeting(id: meeting.id) == before)
            #expect(try store.meeting(id: other.id)?.lines.map(\.speakerID) == [nil])
        }
    }

    @Test func speakerSortingCommitsAssignmentsAndReadyTogether() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .sorting)
            try store.createMeeting(meeting)
            let line = try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "x", text: "X")
            let speaker = MeetingSpeakerRecord(label: 1)
            let before = try #require(try store.meeting(id: meeting.id))
            #expect(throws: TakeStoreError.lineNotFound(line + 1)) {
                try store.completeSpeakerSorting(
                    of: meeting.id, speakers: [speaker],
                    lines: [line: speaker.id, line + 1: speaker.id])
            }
            #expect(try store.meeting(id: meeting.id) == before)
            try store.completeSpeakerSorting(
                of: meeting.id, speakers: [speaker], lines: [line: speaker.id])
            try store.renameSpeaker(id: speaker.id, to: "Priya")
            let ready = try #require(try store.meeting(id: meeting.id))
            #expect(ready.meeting.state == .ready)
            #expect(ready.lines.map(\.speakerID) == [speaker.id])
            #expect(ready.speakers.map(\.name) == ["Priya"])
            #expect(throws: TakeStoreError.meetingNotSorting(meeting.id)) {
                try store.completeSpeakerSorting(of: meeting.id, speakers: [], lines: [:])
            }
            #expect(try store.meeting(id: meeting.id) == ready)
        }
    }

    // ADR 0016 D28
    @Test func liveSpeakersAreKeptOnlyWhileTheMeetingRecords() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .recording)
            try store.createMeeting(meeting)
            let first = try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "x", text: "X")
            let second = try store.appendLine(
                to: meeting.id, track: .call, start: 1, end: 2, heard: "y", text: "Y")
            let one = MeetingSpeakerRecord(label: 1)
            try store.keepLiveSpeakers(
                of: meeting.id, reading: 1, speakers: [one], lines: [first: one.id])
            let two = MeetingSpeakerRecord(label: 2)
            try store.keepLiveSpeakers(
                of: meeting.id, reading: 2, speakers: [one, two],
                lines: [first: one.id, second: two.id])
            let kept = try #require(try store.meeting(id: meeting.id))
            #expect(kept.lines.map(\.speakerID) == [one.id, two.id])
            #expect(kept.speakers.map(\.label) == [1, 2])
            try store.endMeeting(id: meeting.id, at: Date(), state: .sorting)
            #expect(throws: TakeStoreError.meetingNotRecording(meeting.id)) {
                try store.keepLiveSpeakers(of: meeting.id, reading: 3, speakers: [], lines: [:])
            }
            #expect(try store.meeting(id: meeting.id)?.lines.map(\.speakerID) == [one.id, two.id])
            let unknown = UUID()
            #expect(throws: TakeStoreError.meetingNotFound(unknown)) {
                try store.keepLiveSpeakers(of: unknown, reading: 1, speakers: [], lines: [:])
            }
        }
    }

    // ADR 0016 D28
    @Test func aLiveReadingThatReachesTheStoreAfterANewerOneIsRefused() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .recording)
            try store.createMeeting(meeting)
            let first = try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "x", text: "X")
            let last = try store.appendLine(
                to: meeting.id, track: .call, start: 1, end: 2, heard: "y", text: "Y")
            let one = MeetingSpeakerRecord(label: 1)
            let two = MeetingSpeakerRecord(label: 2)
            try store.keepLiveSpeakers(
                of: meeting.id, reading: 2, speakers: [one, two],
                lines: [first: one.id, last: two.id])
            #expect(throws: TakeStoreError.liveSpeakersOutdated(meeting.id)) {
                try store.keepLiveSpeakers(
                    of: meeting.id, reading: 1, speakers: [one], lines: [first: one.id])
            }
            try store.endMeeting(id: meeting.id, at: Date(), state: .interrupted)
            #expect(
                try store.meeting(id: meeting.id)?.lines.map(\.speakerID) == [one.id, two.id],
                "Quit's newest reading stays when the keeper's older write lands before the meeting ends"
            )
        }
    }

    // ADR 0016 D28
    @Test func aLiveReadingLeavesEveryLineItDoesNotNameWithNoSpeaker() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .recording)
            try store.createMeeting(meeting)
            let lines = try (0..<3).map { index in
                try store.appendLine(
                    to: meeting.id, track: .call, start: Double(index), end: Double(index) + 1,
                    heard: "x", text: "X")
            }
            let you = try store.appendLine(
                to: meeting.id, track: .you, start: 4, end: 5, heard: "y", text: "Y")
            let one = MeetingSpeakerRecord(label: 1)
            let two = MeetingSpeakerRecord(label: 2)
            let me = MeetingSpeakerRecord(label: 3, name: "Wren Halloway", nameSource: .person)
            try store.replaceSpeakers(
                of: meeting.id, with: [one, two, me],
                lines: [lines[0]: one.id, lines[1]: two.id, lines[2]: two.id, you: me.id])
            let odile = MeetingSpeakerRecord(
                id: two.id, label: 2, name: "Odile Brun", nameSource: .voiceprint)
            try store.keepLiveSpeakers(
                of: meeting.id, reading: 1, speakers: [one, odile],
                lines: [lines[0]: one.id, lines[2]: odile.id])
            let kept = try #require(try store.meeting(id: meeting.id))
            #expect(kept.lines.map(\.speakerID) == [one.id, nil, two.id, nil])
            #expect(kept.speakers == [one, odile])
            #expect(throws: TakeStoreError.lineNotFound(99)) {
                try store.keepLiveSpeakers(
                    of: meeting.id, reading: 2, speakers: [one], lines: [99: one.id])
            }
            #expect(try store.meeting(id: meeting.id) == kept, "a refused write changes nothing")
        }
    }

    @Test func renamingASpeakerRenamesEveryLineOfThatVoice() throws {
        try withStore { store in
            let first = MeetingSpeakerRecord(label: 1)
            let second = MeetingSpeakerRecord(label: 2)
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting, speakers: [first, second])
            for index in 0..<4 {
                try store.appendLine(
                    to: meeting.id, track: .call,
                    speakerID: index.isMultiple(of: 2) ? first.id : second.id,
                    start: Double(index), end: Double(index) + 1, heard: "x", text: "X")
            }
            try store.renameSpeaker(id: first.id, to: "Fetan")

            let read = try #require(try store.meeting(id: meeting.id))
            let speakers = Dictionary(uniqueKeysWithValues: read.speakers.map { ($0.id, $0) })
            #expect(
                read.lines.map { $0.speakerID.flatMap { speakers[$0]?.label } } == [1, 2, 1, 2])
            #expect(
                read.lines.map { $0.speakerID.flatMap { speakers[$0]?.name } } == [
                    "Fetan", nil, "Fetan", nil,
                ])
            #expect(read.speakers[0].nameSource == .person)

            try store.renameSpeaker(id: first.id, to: nil)
            let cleared = try #require(try store.meeting(id: meeting.id)?.speakers[0])
            #expect(cleared.name == nil)
            #expect(cleared.nameSource == nil)
            let missing = UUID()
            #expect(throws: TakeStoreError.speakerNotFound(missing)) {
                try store.renameSpeaker(id: missing, to: "X")
            }
        }
    }

    @Test func namingUnsortedLinesGivesThemOneNewSpeakerAfterTheOthers() throws {
        try withStore { store in
            let first = MeetingSpeakerRecord(label: 1)
            let second = MeetingSpeakerRecord(label: 2, name: "Fetan", nameSource: .meet)
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting, speakers: [first, second])
            let tracks: [(MeetingLineRecord.Track, UUID?)] = [
                (.call, first.id), (.call, nil), (.you, nil), (.call, nil), (.call, second.id),
            ]
            for (index, line) in tracks.enumerated() {
                try store.appendLine(
                    to: meeting.id, track: line.0, speakerID: line.1, start: Double(index),
                    end: Double(index) + 1, heard: "x", text: "X")
            }

            let named = try store.nameUnsortedLines(of: meeting.id, track: .call, to: "Priya")

            let read = try #require(try store.meeting(id: meeting.id))
            let speaker = try #require(read.speakers.first { $0.id == named })
            #expect(speaker.label == 3)
            #expect(speaker.name == "Priya")
            #expect(speaker.nameSource == .person)
            #expect(Array(read.speakers.prefix(2)) == [first, second])
            #expect(read.lines.map(\.speakerID) == [first.id, named, nil, named, second.id])
        }
    }

    @Test func namingTheYouTrackRenamesItsSpeakerAndGathersItsLines() throws {
        try withStore { store in
            let you = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you)
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting, speakers: [you])
            for (index, speaker) in [you.id, nil, nil].enumerated() {
                try store.appendLine(
                    to: meeting.id, track: index == 2 ? .call : .you, speakerID: speaker,
                    start: Double(index), end: Double(index) + 1, heard: "x", text: "X")
            }

            let named = try store.nameUnsortedLines(
                of: meeting.id, track: .you, speaker: you.id, to: "Robin")

            #expect(named == you.id)
            let read = try #require(try store.meeting(id: meeting.id))
            #expect(read.speakers.map(\.name) == ["Robin"])
            #expect(read.speakers.map(\.nameSource) == [.person])
            #expect(read.lines.map(\.speakerID) == [you.id, you.id, nil])
        }
    }

    @Test func namingUnsortedLinesOfAnUnknownMeetingOrSpeakerChangesNothing() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .ready)
            let other = Self.meeting(state: .ready)
            let theirs = MeetingSpeakerRecord(label: 1)
            try store.createMeeting(meeting)
            try store.createMeeting(other, speakers: [theirs])
            try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "x", text: "X")
            let before = try store.meeting(id: meeting.id)

            let missing = UUID()
            #expect(throws: TakeStoreError.meetingNotFound(missing)) {
                try store.nameUnsortedLines(of: missing, track: .call, to: "Priya")
            }
            #expect(throws: TakeStoreError.speakerNotFound(theirs.id)) {
                try store.nameUnsortedLines(
                    of: meeting.id, track: .call, speaker: theirs.id, to: "Priya")
            }
            #expect(try store.meeting(id: meeting.id) == before)
            #expect(try store.meeting(id: other.id)?.speakers == [theirs])
        }
    }

    @Test func theListKnowsWhichSpeakerTheYouTrackPointsAt() throws {
        try withStore { store in
            let you = MeetingSpeakerRecord(label: 2, name: "Robin", nameSource: .person)
            let them = MeetingSpeakerRecord(label: 1)
            let meeting = Self.meeting(state: .ready)
            let unsorted = Self.meeting(startedAt: Self.day.addingTimeInterval(-60), state: .ready)
            try store.createMeeting(meeting, speakers: [them, you])
            try store.createMeeting(unsorted)
            try store.appendLine(
                to: meeting.id, track: .call, speakerID: them.id, start: 0, end: 1, heard: "x",
                text: "X")
            try store.appendLine(
                to: meeting.id, track: .you, speakerID: you.id, start: 1, end: 2, heard: "y",
                text: "Y")
            try store.appendLine(
                to: unsorted.id, track: .you, start: 0, end: 1, heard: "z", text: "Z")

            let summaries = try store.meetings(limit: 10)
            #expect(summaries.map(\.you) == [you.id, nil])
        }
    }

    // ADR 0007 D111
    @Test func theListPicksTheSpeakerOfTheEarliestYouLineAsTheOpenMeetingDoes() throws {
        try withStore { store in
            let early = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .person)
            let late = MeetingSpeakerRecord(label: 2, name: "Sam", nameSource: .person)
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting, speakers: [early, late])
            try store.appendLine(
                to: meeting.id, track: .you, speakerID: late.id, start: 5, end: 6, heard: "b",
                text: "B")
            try store.appendLine(
                to: meeting.id, track: .you, speakerID: early.id, start: 1, end: 2, heard: "a",
                text: "A")

            let open = try #require(try store.meeting(id: meeting.id))
            #expect(
                open.lines.first { $0.track == .you && $0.speakerID != nil }?.speakerID
                    == early.id)
            #expect(try store.meetings(limit: 10).map(\.you) == [early.id])
        }
    }

    // ADR 0007 D111
    @Test func aTypedNameIsReadBackAfterTheStoreIsReopened() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let speaker = MeetingSpeakerRecord(label: 1)
            let meeting = Self.meeting(state: .ready)
            let you: UUID
            do {
                let store = try TakeStore(directory: directory, custody: custody)
                try store.createMeeting(meeting, speakers: [speaker])
                try store.appendLine(
                    to: meeting.id, track: .call, speakerID: speaker.id, start: 0, end: 1,
                    heard: "a", text: "A")
                try store.appendLine(
                    to: meeting.id, track: .you, start: 1, end: 2, heard: "b", text: "B")
                try store.renameSpeaker(id: speaker.id, to: "Priya")
                you = try store.nameUnsortedLines(of: meeting.id, track: .you, to: "Robin")
            }

            let reopened = try TakeStore(directory: directory, custody: custody)

            let read = try #require(try reopened.meeting(id: meeting.id))
            #expect(read.speakers.map(\.name) == ["Priya", "Robin"])
            #expect(read.speakers.map(\.nameSource) == [.person, .person])
            #expect(read.lines.map(\.speakerID) == [speaker.id, you])
            #expect(try reopened.meetings(limit: 10).map(\.you) == [you])
        }
    }

    @Test func aSpeakerThatGoesLeavesItsLinesWithNoSpeaker() throws {
        try withStore { store in
            let speaker = MeetingSpeakerRecord(label: 1)
            let meeting = Self.meeting()
            try store.createMeeting(meeting, speakers: [speaker])
            try store.appendLine(
                to: meeting.id, track: .call, speakerID: speaker.id, start: 0, end: 1,
                heard: "a", text: "A")
            try store.queue.write { db in
                try db.execute(
                    sql: "DELETE FROM meeting_speakers WHERE id = ?",
                    arguments: [speaker.id.uuidString])
            }
            let read = try #require(try store.meeting(id: meeting.id))
            #expect(read.speakers.isEmpty)
            #expect(read.lines.map(\.speakerID) == [nil])
            #expect(read.lines.map(\.text) == ["A"])
        }
    }

    // ADR 0007 D117
    @Test func aNameSourceThisBuildDoesNotKnowReadsAsNone() throws {
        try withStore { store in
            let speaker = MeetingSpeakerRecord(
                label: 1, name: "Wren", nameSource: .person, voice: [1, 0], speech: 60)
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting, speakers: [speaker])
            #expect(try store.voiceprints().map(\.name) == ["Wren"])
            try store.queue.write { db in
                try db.execute(
                    sql: "UPDATE meeting_speakers SET nameSource = ? WHERE id = ?",
                    arguments: ["someday", speaker.id.uuidString])
            }
            let read = try #require(try store.meeting(id: meeting.id))
            #expect(read.speakers.map(\.name) == ["Wren"])
            #expect(read.speakers.map(\.nameSource) == [nil])
            #expect(try store.meetings(limit: 10).map(\.meeting.id) == [meeting.id])
            #expect(
                try store.voiceprints().isEmpty, "a source this build does not know teaches nothing"
            )
        }
    }

    // ADR 0007 D117
    @Test func aMeetingNameFromASourceThisBuildDoesNotKnowIsLeftOut() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting)
            try store.addMeetingNames(
                [
                    MeetingName(name: "Wren", source: .meet),
                    MeetingName(name: "Juno", source: .invite),
                ],
                to: meeting.id)
            try store.queue.write { db in
                try db.execute(
                    sql: "UPDATE meeting_names SET source = ? WHERE name = ?",
                    arguments: ["someday", "Wren"])
            }
            #expect(
                try store.queue.read { try TakeStore.meetingNames(of: meeting.id, $0) } == [
                    MeetingName(name: "Juno", source: .invite)
                ]
            )
            #expect(try store.storedMeeting(id: meeting.id)?.names.map(\.name) == ["Juno"])
        }
    }

    @Test func deletingAMeetingTakesEverythingStoredForItAndNothingElse() throws {
        try withStore { store in
            let take = TakeRecord(
                startedAt: Self.day, durationMs: 1, rawText: "a", finalText: "A", mode: .dictate)
            try store.save(take, audio: nil)
            var kept: MeetingRecord?
            for index in 0..<2 {
                let meeting = Self.meeting(startedAt: Self.day.addingTimeInterval(Double(index)))
                let speaker = MeetingSpeakerRecord(label: 1)
                try store.createMeeting(meeting, speakers: [speaker])
                try store.appendLine(
                    to: meeting.id, track: .call, speakerID: speaker.id, start: 0, end: 1,
                    heard: "a", text: "A")
                try store.addMeetingNames(
                    [MeetingName(name: "Priya", source: .meet)], to: meeting.id)
                try store.addSpeakingMarks(
                    [SpeakingMark(name: "Priya", start: 0, end: 1)], to: meeting.id)
                try store.addBookmark(at: 0.5, to: meeting.id)
                if index == 0 {
                    try store.deleteMeeting(id: meeting.id)
                } else {
                    kept = meeting
                }
            }
            try store.deleteMeeting(id: UUID())
            for table in Self.meetingTables {
                #expect(try count(table, in: store) == 1, "\(table)")
            }
            #expect(try store.meetings(limit: 10).map(\.meeting) == [kept].compactMap(\.self))
            #expect(try store.takes(limit: 10) == [take])
        }
    }

    @Test func theListCarriesEachMeetingsFirstAndLatestLineInTimeOrder() throws {
        try withStore { store in
            let meeting = Self.meeting()
            try store.createMeeting(meeting)
            try store.appendLine(
                to: meeting.id, track: .call, start: 9, end: 11, heard: "c", text: "Third")
            try store.appendLine(
                to: meeting.id, track: .you, start: 1, end: 2, heard: "a", text: "First")
            try store.appendLine(
                to: meeting.id, track: .call, start: 4, end: 6, heard: "b", text: "Second")
            let summary = try #require(try store.meetings(limit: 1).first)
            #expect(summary.firstLine == "First")
            #expect(summary.lastLine == "Third")
        }
    }

    // ADR 0007 D110
    @Test func aDeletedMeetingRestoresWithEverythingStoredForItAndItsLineIDs() throws {
        try withStore { store in
            let meeting = Self.meeting(state: .ready)
            let you = MeetingSpeakerRecord(label: 1, name: "You", nameSource: .you)
            let other = MeetingSpeakerRecord(label: 2, name: "Priya", nameSource: .meet)
            try store.createMeeting(meeting, speakers: [you, other])
            let first = try store.appendLine(
                to: meeting.id, track: .you, speakerID: you.id, start: 0.5, end: 2, heard: "hi",
                text: "Hi.", words: [MeetingWord(text: "hi", start: 0.5, end: 0.9)])
            let second = try store.appendLine(
                to: meeting.id, track: .call, speakerID: other.id, start: 3, end: 5,
                heard: "hello there", text: "Hello there.")
            try store.updateLine(id: second, text: "Hello, there.")
            try store.addMeetingNames([MeetingName(name: "Priya", source: .meet)], to: meeting.id)
            try store.addSpeakingMarks(
                [SpeakingMark(name: "Priya", start: 3, end: 5)], to: meeting.id)
            try store.addBookmark(at: 4, to: meeting.id)
            try store.addBookmark(at: 1.5, to: meeting.id)
            try store.endMeeting(id: meeting.id, at: Self.day.addingTimeInterval(60), state: .ready)

            let stored = try #require(try store.storedMeeting(id: meeting.id))
            #expect(stored.lines.map(\.id) == [first, second])
            #expect(stored.bookmarks == [1.5, 4])
            #expect(stored.lines.last?.edited == true)
            try store.deleteMeeting(id: meeting.id)
            #expect(try store.storedMeeting(id: meeting.id) == nil)
            try store.restore(stored)
            #expect(try store.storedMeeting(id: meeting.id) == stored)
            #expect(try store.bookmarks(of: meeting.id) == [1.5, 4])
            #expect(try store.meeting(id: meeting.id)?.lines.map(\.id) == [first, second])
            let next = try store.appendLine(
                to: meeting.id, track: .you, start: 6, end: 7, heard: "bye", text: "Bye.")
            #expect(next > second)
            #expect(throws: (any Error).self) { try store.restore(stored) }
            #expect(try store.meeting(id: meeting.id)?.lines.count == 3)
            #expect(try store.storedMeeting(id: UUID()) == nil)
        }
    }

    @Test func pruningRemovesOlderMeetingsButNotOnesStillRecordingOrSorting() throws {
        try withStore { store in
            let cutoff = Self.day.addingTimeInterval(86_400)
            let old = [MeetingRecord.State.ready, .interrupted, .recording, .sorting].map {
                Self.meeting(startedAt: Self.day, state: $0)
            }
            let recent = Self.meeting(startedAt: cutoff, state: .ready)
            for meeting in old + [recent] {
                try store.createMeeting(meeting, speakers: [MeetingSpeakerRecord(label: 1)])
                try store.appendLine(
                    to: meeting.id, track: .call, start: 0, end: 1, heard: "a", text: "A")
                try store.addBookmark(at: 0.5, to: meeting.id)
            }
            #expect(try store.deleteMeetings(startedBefore: cutoff) == 2)
            #expect(
                Set(try store.meetings(limit: 10).map(\.meeting.id))
                    == [old[2].id, old[3].id, recent.id])
            #expect(try count("meeting_lines", in: store) == 3)
            #expect(try count("meeting_speakers", in: store) == 3)
            #expect(try count("meeting_bookmarks", in: store) == 3)
            #expect(try store.deleteMeetings(startedBefore: cutoff) == 0)
        }
    }

    @Test func recoveryKeepsUnfinishedMeetingsWithTheirLines() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let recording = Self.meeting(state: .recording)
            let sorting = Self.meeting()
            let stopped = sorting.startedAt.addingTimeInterval(10)
            let ready = Self.meeting(state: .ready)
            do {
                let store = try TakeStore(directory: directory, custody: custody)
                for meeting in [recording, sorting, ready] {
                    try store.createMeeting(meeting)
                    try store.appendLine(
                        to: meeting.id, track: .call, start: 0, end: 4, heard: "a", text: "A")
                }
                try store.endMeeting(id: sorting.id, at: stopped, state: .sorting)
            }
            let store = try TakeStore(directory: directory, custody: custody)
            #expect(try store.interruptUnfinishedMeetings() == 2)
            let states = Dictionary(
                uniqueKeysWithValues: try store.meetings(limit: 10).map {
                    ($0.meeting.id, $0.meeting.state)
                })
            #expect(
                states == [
                    recording.id: .interrupted, sorting.id: .interrupted, ready.id: .ready,
                ])
            let interrupted = try #require(try store.meeting(id: recording.id))
            #expect(interrupted.lines.map(\.text) == ["A"])
            #expect(interrupted.meeting.endedAt == nil)
            #expect(try store.meeting(id: sorting.id)?.meeting.endedAt == stopped)
            #expect(
                try store.meetings(limit: 10).first { $0.meeting.id == recording.id }?.duration == 4
            )
            #expect(try store.interruptUnfinishedMeetings() == 0)
        }
    }

    private func summary(_ id: UUID, in store: TakeStore) throws -> MeetingSummary {
        let read = try #require(try store.meeting(id: id))
        let speakers = read.speakers.map { speaker in
            var speaker = speaker
            speaker.voice = nil
            speaker.speech = nil
            return speaker
        }
        return MeetingSummary(
            meeting: read.meeting,
            duration: read.meeting.endedAt.map { $0.timeIntervalSince(read.meeting.startedAt) }
                ?? read.lines.map(\.end).max() ?? 0,
            lineCount: read.lines.count, speakers: speakers, firstLine: read.lines.first?.text,
            lastLine: read.lines.last?.text,
            you: read.lines.first { $0.track == .you && $0.speakerID != nil }?.speakerID)
    }

    // ADR 0007 D121
    @Test func theListSaysWhatEachMeetingsLinesSay() throws {
        try withStore { store in
            let states: [MeetingRecord.State] = [.recording, .sorting, .ready, .interrupted]
            for (place, state) in states.enumerated() {
                for lines in [0, 1, 7] {
                    for hasSpeakers in [false, true] {
                        var meeting = Self.meeting(
                            startedAt: Self.day.addingTimeInterval(Double(place * 10 + lines)),
                            state: state)
                        if state == .ready || state == .sorting {
                            meeting.endedAt = meeting.startedAt.addingTimeInterval(500)
                        }
                        let speakers =
                            hasSpeakers
                            ? [
                                MeetingSpeakerRecord(
                                    label: 1, name: "Wren", nameSource: .person, voice: [1, 0],
                                    speech: 40),
                                MeetingSpeakerRecord(label: 2, voice: [0, 1], speech: 9),
                            ] : []
                        try store.createMeeting(meeting, speakers: speakers)
                        for line in 0..<lines {
                            try store.appendLine(
                                to: meeting.id, track: line % 3 == 1 ? .you : .call,
                                speakerID: line > 3 ? speakers.first?.id : nil,
                                start: Double(line * 5 % 11 / 2), end: Double(30 - line),
                                heard: "h\(line)", text: "Line \(line)")
                        }
                    }
                }
            }
            let all = try store.meetings(limit: 100)
            #expect(all.count == 24)
            #expect(all == (try all.map { try summary($0.meeting.id, in: store) }))
            #expect(all == (try store.meetings(limit: 100)))
        }
    }

    private func expectTheListIsRead(
        in store: TakeStore, _ step: Comment, at location: SourceLocation = #_sourceLocation
    ) throws {
        let listed = try store.meetings(limit: 100)
        #expect(
            listed == (try listed.map { try summary($0.meeting.id, in: store) }), step,
            sourceLocation: location)
        #expect(
            listed.count == (try count("meetings", in: store)), step, sourceLocation: location)
    }

    // ADR 0007 D121
    @Test func aMeetingNothingWroteToIsNotReadAgain() throws {
        try withStore { store in
            let meetings = (0..<3).map {
                Self.meeting(startedAt: Self.day.addingTimeInterval(Double(-$0)), state: .ready)
            }
            for meeting in meetings { try store.createMeeting(meeting) }
            _ = try store.meetings(limit: 10)
            store.listed.withLock { listed in
                for id in listed.summaries.keys { listed.summaries[id]?.firstLine = "kept" }
            }
            try store.appendLine(
                to: meetings[1].id, track: .you, start: 0, end: 1, heard: "a", text: "A")
            #expect(try store.meetings(limit: 10).map(\.firstLine) == ["kept", "A", "kept"])
        }
    }

    // ADR 0007 D121
    @Test func noWriteToAMeetingCanLeaveTheListAsItWas() throws {
        try withStore { store in
            let ids = try (0..<4).map { index in
                let speakers = [MeetingSpeakerRecord(label: 1), MeetingSpeakerRecord(label: 2)]
                let meeting = Self.meeting(
                    startedAt: Self.day.addingTimeInterval(Double(-index)), state: .ready)
                try store.createMeeting(meeting, speakers: speakers)
                for line in 0..<3 {
                    try store.appendLine(
                        to: meeting.id, track: line == 1 ? .you : .call,
                        speakerID: speakers[line % 2].id, start: Double(line),
                        end: Double(line + 1), heard: "a", text: "Line \(line)")
                }
                return meeting.id.uuidString
            }
            try expectTheListIsRead(in: store, "the first list")
            let triggers = try store.queue.read { db in
                try Int.fetchOne(
                    db, sql: "SELECT COUNT(*) FROM temp.sqlite_master WHERE type = 'trigger'")
            }
            #expect(triggers == 9, "insert, update and delete of three tables")
            let (one, other) = ("'\(ids[1])'", "'\(ids[3])'")
            let writes: [String] = [
                "UPDATE meeting_lines SET text = 'Reworded' WHERE meetingID = \(one)",
                "UPDATE meeting_lines SET text = 'Reworded again' WHERE meetingID = \(one)",
                "UPDATE meeting_lines SET endSeconds = 90, startSeconds = 9 - startSeconds WHERE meetingID = \(one)",
                "UPDATE meeting_lines SET track = 'call' WHERE meetingID = \(one)",
                "UPDATE meeting_lines SET track = 'you' WHERE meetingID = \(one)",
                "UPDATE meetings SET endedAt = startedAt + 60 WHERE id = \(one)",
                "UPDATE meetings SET endedAt = NULL, title = 'Plan' WHERE id = \(one)",
                "UPDATE meeting_speakers SET name = 'Wren' WHERE meetingID = \(one)",
                "UPDATE meeting_speakers SET label = label + 5 WHERE meetingID = \(one)",
                "INSERT INTO meeting_speakers (id, meetingID, label) VALUES ('\(UUID().uuidString)', \(one), 9)",
                "UPDATE meeting_speakers SET meetingID = \(other) WHERE label = 9",
                "DELETE FROM meeting_speakers WHERE label = 9",
                "INSERT OR IGNORE INTO meeting_lines (meetingID, track, startSeconds, endSeconds, heard, text) VALUES (\(one), 'call', 20, 21, 'z', 'Z')",
                "DELETE FROM meeting_speakers WHERE label = 6 AND meetingID = \(one)",
                "UPDATE meeting_lines SET meetingID = \(other) WHERE startSeconds = 9 AND meetingID = \(one)",
                "INSERT OR REPLACE INTO meeting_lines (id, meetingID, track, startSeconds, endSeconds, heard, text) SELECT MIN(id), \(other), 'call', 0, 1, 'r', 'R' FROM meeting_lines WHERE meetingID = \(one)",
                "UPDATE OR REPLACE meeting_lines SET id = (SELECT MIN(id) FROM meeting_lines WHERE meetingID = \(one)) WHERE id = (SELECT MIN(id) FROM meeting_lines WHERE meetingID = \(other))",
                "INSERT INTO meeting_lines (meetingID, track, startSeconds, endSeconds, heard, text) VALUES (\(one), 'call', 30, 31, 'l', 'L')",
                "DELETE FROM meeting_lines WHERE meetingID = \(one)",
                "DELETE FROM meetings WHERE id = \(one)",
            ]
            for sql in writes {
                let changed = try store.queue.write { db in
                    try db.execute(sql: sql)
                    return db.changesCount
                }
                #expect(changed > 0, "\(sql)")
                try expectTheListIsRead(in: store, "\(sql)")
            }
            #expect(throws: DatabaseError.self) {
                try store.queue.write { db in
                    try db.execute(sql: "UPDATE meeting_lines SET text = 'Undone'")
                    try db.execute(sql: "INSERT INTO meetings (id) VALUES (NULL)")
                }
            }
            try expectTheListIsRead(in: store, "a write rolled back")
            try store.queue.write { try $0.execute(sql: "UPDATE meeting_lines SET text = 'Last'") }
            try expectTheListIsRead(in: store, "a write after the one rolled back")
            #expect(try store.meetings(limit: 1).first?.firstLine == "Last")
            try store.deleteHistory()
            #expect(store.listed.withLock { $0.summaries.isEmpty }, "text of a deleted meeting")
            #expect(try store.meetings(limit: 10).isEmpty)
            let next = Self.meeting(state: .ready)
            try store.createMeeting(next)
            let line = try store.appendLine(
                to: next.id, track: .call, start: 0, end: 1, heard: "a", text: "A")
            try expectTheListIsRead(in: store, "a meeting after Delete All")
            try store.updateLine(id: line, text: "B")
            try expectTheListIsRead(in: store, "a write after Delete All")
            #expect(try store.meetings(limit: 1).first?.firstLine == "B")
        }
    }

    // ADR 0007 D121
    @Test func aListReadDuringDeleteAllKeepsNoTextOfADeletedMeeting() throws {
        for round in 0..<40 {
            try withStore { store in
                for _ in 0..<20 {
                    let meeting = Self.meeting(state: .ready)
                    try store.createMeeting(meeting)
                    try store.appendLine(
                        to: meeting.id, track: .call, start: 0, end: 1, heard: "a", text: "A")
                }
                #expect(try store.meetings(limit: 50).count == 20)
                DispatchQueue.concurrentPerform(iterations: 4) { index in
                    #expect(throws: Never.self) {
                        if index == 0 {
                            try store.deleteHistory()
                        } else {
                            for _ in 0..<30 { _ = try store.meetings(limit: 50) }
                        }
                    }
                }
                #expect(store.listed.withLock { $0.summaries.isEmpty }, "round \(round)")
            }
        }
    }

    // ADR 0007 D121
    @Test func aWriteThroughAnotherConnectionIsReadToo() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(directory: directory, custody: custody)
            let meeting = Self.meeting(state: .ready)
            try store.createMeeting(meeting)
            let line = try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "a", text: "A")
            let beside = try TakeStore(directory: directory, custody: custody, sweepsAudio: false)
            #expect(try store.meetings(limit: 1).first?.firstLine == "A")
            try beside.updateLine(id: line, text: "B")
            #expect(try store.meetings(limit: 1).first?.firstLine == "B")
            try beside.updateLine(id: line, text: "C")
            #expect(try store.meetings(limit: 1).first?.firstLine == "C")
            try beside.close()
        }
    }

    // ADR 0007 D121
    @Test func aMeetingReadWithoutItsWordsHasEverythingElse() throws {
        try withStore { store in
            let speaker = MeetingSpeakerRecord(label: 1, voice: [1, 0], speech: 40)
            let meeting = Self.meeting()
            try store.createMeeting(meeting, speakers: [speaker])
            let line = try store.appendLine(
                to: meeting.id, track: .call, speakerID: speaker.id, start: 1, end: 2,
                heard: "a b", text: "A b.",
                words: [
                    MeetingWord(text: "a", start: 1, end: 1.5),
                    MeetingWord(text: "b", start: 1.5, end: 2),
                ])
            try store.updateLine(id: line, text: "A, b.")
            var whole = try #require(try store.meeting(id: meeting.id))
            #expect(whole.lines.first?.words.count == 2)
            whole.lines[0].words = []
            #expect(try store.meeting(id: meeting.id, words: false) == whole)
            #expect(try store.meeting(id: UUID(), words: false) == nil)
        }
    }

    @Test func meetingTextIsNotReadableInTheDatabaseFile() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let meeting = Self.meeting(title: "Quarterly zebra review")
            try store.createMeeting(
                meeting, speakers: [MeetingSpeakerRecord(label: 1, name: "Xylophonist")])
            try store.appendLine(
                to: meeting.id, track: .call, start: 0, end: 1, heard: "okapi", text: "Okapi.")
            let bytes = try Data(contentsOf: directory.appending(path: TakeStore.databaseName))
            for plain in ["zebra", "Xylophonist", "okapi", "Okapi", "meeting_lines"] {
                #expect(!bytes.contains(Data(plain.utf8)), "\(plain)")
            }
        }
    }
}
