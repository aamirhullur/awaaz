import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D120
@Suite struct SpeakerClueStoreTests {
    private func withStore(_ body: (TakeStore) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            try body(TakeStore(directory: directory, custody: InMemoryKeyCustody()))
        }
    }

    private static func clue(line: Int64 = 1) -> SpeakerClue {
        SpeakerClue(name: "Tom Becker", kind: .thanked, line: line, words: "Thanks, Tom")
    }

    private func clued(in store: TakeStore) throws -> Int {
        try store.queue.read { db in
            try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM meeting_speakers
                    WHERE COALESCE(clueName, clueKind, clueLine, clueWords) IS NOT NULL
                    """) ?? 0
        }
    }

    @Test func aClueIsStillThereAfterTheStoreIsReopened() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody(key: .random())
            let meeting = MeetingStoreTests.meeting(state: .sorting)
            let asked = MeetingSpeakerRecord(label: 1, clue: Self.clue(line: 7))
            let silent = MeetingSpeakerRecord(label: 2)
            do {
                let store = try TakeStore(directory: directory, custody: custody)
                try store.createMeeting(meeting)
                try store.completeSpeakerSorting(
                    of: meeting.id, speakers: [asked, silent], lines: [:])
            }
            let store = try TakeStore(directory: directory, custody: custody)
            #expect(try store.meeting(id: meeting.id)?.speakers == [asked, silent])
            #expect(try store.meeting(id: meeting.id)?.meeting.state == .ready)
        }
    }

    @Test func aVoiceWithANameStoresNoClue() throws {
        try withStore { store in
            let meeting = MeetingStoreTests.meeting(state: .ready)
            try store.createMeeting(
                meeting,
                speakers: [
                    MeetingSpeakerRecord(
                        label: 1, name: "Raj Patel", nameSource: .meet, clue: Self.clue())
                ])
            #expect(try clued(in: store) == 0)
            #expect(try store.meeting(id: meeting.id)?.speakers.map(\.clue) == [nil])
        }
    }

    @Test func namingTheVoiceTakesTheClueOffTheDiskAndPuttingItsRecordBackReturnsIt() throws {
        try withStore { store in
            let meeting = MeetingStoreTests.meeting(state: .ready)
            let asked = MeetingSpeakerRecord(label: 1, clue: Self.clue())
            try store.createMeeting(meeting, speakers: [asked])
            #expect(try clued(in: store) == 1)
            try store.renameSpeaker(id: asked.id, to: "Raj Patel")
            #expect(try clued(in: store) == 0)
            try store.replaceSpeakers(of: meeting.id, with: [asked], lines: [:])
            #expect(try store.meeting(id: meeting.id)?.speakers == [asked])
            try store.nameUnsortedLines(
                of: meeting.id, track: .you, speaker: asked.id, to: "Raj Patel")
            #expect(try clued(in: store) == 0)
        }
    }

    @Test func aDeletedMeetingLeavesNoClueAndRestoringItBringsTheClueBack() throws {
        try withStore { store in
            let meeting = MeetingStoreTests.meeting(state: .ready)
            let asked = MeetingSpeakerRecord(label: 1, clue: Self.clue())
            try store.createMeeting(meeting, speakers: [asked])
            let stored = try #require(try store.storedMeeting(id: meeting.id))
            let deletes: [() throws -> Void] = [
                { try store.deleteMeeting(id: meeting.id) },
                { _ = try store.deleteAllMeetings() },
                { _ = try store.deleteMeetings(startedBefore: .distantFuture) },
            ]
            for delete in deletes {
                try delete()
                #expect(try clued(in: store) == 0)
                try store.restore(stored)
                #expect(try store.meeting(id: meeting.id)?.speakers == [asked])
            }
        }
    }

    @Test func aKindThisBuildDoesNotKnowReadsAsNoClue() throws {
        try withStore { store in
            let meeting = MeetingStoreTests.meeting(state: .ready)
            let asked = MeetingSpeakerRecord(label: 1, clue: Self.clue())
            try store.createMeeting(meeting, speakers: [asked])
            try store.queue.write { db in
                try db.execute(sql: "UPDATE meeting_speakers SET clueKind = 'someday'")
            }
            #expect(try store.meeting(id: meeting.id)?.speakers.map(\.clue) == [nil])
            #expect(try store.meetings(limit: 10).map(\.meeting.id) == [meeting.id])
        }
    }

    @Test func theExportLeavesTheClueOut() throws {
        try withStore { store in
            let meeting = MeetingStoreTests.meeting(state: .ready)
            try store.createMeeting(
                meeting, speakers: [MeetingSpeakerRecord(label: 1, clue: Self.clue())])
            let stored = try #require(try store.storedMeeting(id: meeting.id))
            let json = String(decoding: try Exporter.encoder.encode(stored), as: UTF8.self)
            #expect(json.contains("\"label\""))
            for left in ["clue", "Tom", "thanked"] {
                #expect(!json.contains(left), "\(left)")
            }
        }
    }

    @Test func aStoreFromBeforeKeepsItsSpeakersWithNoClue() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let meeting = MeetingStoreTests.meeting(state: .ready)
            let speaker = UUID()
            do {
                let queue = try DatabaseQueue(
                    path: directory.appending(path: TakeStore.databaseName).path(
                        percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v17")
                try queue.write { db in
                    try MeetingRow(meeting).insert(db)
                    try db.execute(
                        sql: "INSERT INTO meeting_speakers (id, meetingID, label) VALUES (?, ?, 1)",
                        arguments: [speaker.uuidString, meeting.id.uuidString])
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            #expect(
                try store.meeting(id: meeting.id)?.speakers
                    == [MeetingSpeakerRecord(id: speaker, label: 1)])
        }
    }
}
