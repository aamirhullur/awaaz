import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D123
@Suite struct ExportStreamTests {
    static let day = Date(timeIntervalSinceReferenceDate: 780_000_000)

    static let texts = [
        "", "plim the vorrel", "a \"quoted\" word", "back\\slash and /slash/",
        "one\ntwo\r\n\tthree",
        "\u{2028}line\u{2029}", "caf\u{E9} \u{1F468}\u{200D}\u{1F4BB} \u{65E5}\u{672C}", "[\n  {\n",
        "\u{1}\u{1F}\u{7F}", "],\n  [", String(repeating: "grask it twice ", count: 400),
    ]

    static func text(_ index: Int) -> String { texts[index % texts.count] }

    static func take(_ index: Int, at date: Date) -> TakeRecord {
        TakeRecord(
            startedAt: date, durationMs: index * 137, rawText: text(index),
            finalText: text(index + 1),
            mode: [.dictate, .raw, .rewrite(selection: text(index + 2))][index % 3],
            appBundleID: index % 2 == 0 ? "com.example.notes" : nil,
            appName: index % 2 == 0 ? text(index + 3) : nil,
            windowTitle: index % 5 == 0 ? text(index + 4) : nil,
            receipt: index % 4 == 0
                ? Receipt(
                    appName: "Notes", bundleID: "com.example.notes", text: text(index),
                    insertedAt: date.addingTimeInterval(0.125)) : nil,
            levels: index % 3 == 0 ? (0..<40).map { UInt8($0 * 6) } : [],
            liveText: index % 6 == 0 ? text(index + 5) : nil,
            microphone: index % 2 == 0 ? "Desk Microphone" : nil,
            bridgedMs: index % 7 == 0 ? 700 : nil,
            words: index % 3 == 1
                ? TakeWordsStoreTests.words() : index % 3 == 2 ? [] : nil)
    }

    static func meeting(_ index: Int, at date: Date) -> StoredMeeting {
        let speakers = (0..<(index % 4)).map {
            MeetingSpeakerRecord(
                label: $0 + 1, name: $0 == 0 ? text(index + 1) : nil,
                nameSource: $0 == 0 ? .person : nil)
        }
        let lines = (0..<(index % 5 * 3)).map { line in
            let start = Double(line / 2) * 0.1 + Double(index) / 3
            return MeetingLineRecord(
                id: Int64(index * 100 + line + 1), track: line % 2 == 0 ? .you : .call,
                speakerID: speakers.isEmpty ? nil : speakers[line % speakers.count].id,
                start: start, end: start + 1e-7, heard: text(line), text: text(line + index),
                words: line % 3 == 0 ? [] : [MeetingWord(text: text(line), start: 1.5, end: 1.875)],
                edited: line % 4 == 0)
        }
        return StoredMeeting(
            meeting: MeetingRecord(
                startedAt: date, endedAt: index % 2 == 0 ? date.addingTimeInterval(1800.5) : nil,
                title: index % 3 == 0 ? nil : text(index), appName: index % 2 == 0 ? "Call" : nil,
                state: index % 2 == 0 ? .ready : .interrupted, locale: "en-US",
                ending: index % 4 == 0 ? .quiet : nil),
            speakers: speakers, lines: lines,
            names: index % 2 == 0 ? [MeetingName(name: "Wendle", source: .invite)] : [],
            marks: index % 3 == 0 ? [SpeakingMark(name: "Wendle", start: 0.1, end: 0.3)] : [],
            bookmarks: index % 3 == 1 ? [7.25, 62] : [])
    }

    static func withStore(_ body: (TakeStore, URL) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            try body(store, directory.appending(path: "out"))
        }
    }

    static func files(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
    }

    static func read(_ name: String, in folder: URL) throws -> Data {
        try Data(contentsOf: folder.appending(path: name))
    }

    @Test(arguments: [0, 1, 2, 47])
    func exportAllWritesTheBytesTheWholeArrayEncodesTo(count: Int) throws {
        try Self.withStore { store, out in
            var stored: [StoredMeeting] = []
            for index in 0..<count {
                let date = Self.day.addingTimeInterval(Double(index / 2) * 1000.123)
                try store.save(
                    Self.take(index, at: date), audioData: index % 4 == 1 ? Data([1, 2]) : nil)
                stored.append(Self.meeting(index, at: date))
                try store.restore(stored[index])
            }
            let takes = try store.takes(limit: 1000).compactMap { try store.take(id: $0.id) }
            let meetings = try stored.map(\.meeting).sorted {
                ($0.startedAt, $0.id.uuidString) > ($1.startedAt, $1.id.uuidString)
            }.compactMap { try store.storedMeeting(id: $0.id) }
            #expect(takes.count == count && meetings.count == count)

            let folder = try Exporter(store: store).exportAll(to: out)

            let takesJSON = try Self.read("takes.json", in: folder)
            let meetingsJSON = try Self.read("meetings.json", in: folder)
            #expect(takesJSON == (try Exporter.encoder.encode(takes)))
            #expect(meetingsJSON == (try Exporter.encoder.encode(meetings)))
            #expect(
                try Exporter.decoder.decode([StoredMeeting].self, from: meetingsJSON).map(
                    \.meeting.id) == meetings.map(\.meeting.id))
            #expect(
                try Exporter.decoder.decode([TakeRecord].self, from: takesJSON).map(\.id)
                    == takes.map(\.id))
            #expect(
                try Self.files(in: store.directory.appending(path: "tmp")).isEmpty,
                "the copy of the store is gone")
        }
    }

    @Test(arguments: [true, false])
    func aMomentHoldsStillAndKeepsNoWriteWaiting(clones: Bool) throws {
        try Self.withStore { store, out in
            let kept = Self.take(1, at: Self.day)
            let goneText = Self.take(2, at: Self.day.addingTimeInterval(1))
            let goneAudio = Self.take(3, at: Self.day.addingTimeInterval(2))
            try store.save(kept, audio: nil)
            try store.save(goneText, audio: nil)
            try store.save(goneAudio, audioData: Data([1]))
            let call = Self.meeting(4, at: Self.day)
            try store.restore(call)
            try store.addWord("Vorrel")
            let journal = try store.queue.read { db in
                try String.fetchOne(db, sql: "PRAGMA journal_mode")
            }
            #expect(journal == "delete", "a WAL store's clone would miss what is in its WAL")

            let moment: TakeStore
            if clones {
                moment = try store.moment()
            } else {
                let path = store.directory.appending(path: "copy.sqlite")
                    .path(percentEncoded: false)
                moment = TakeStore(
                    store,
                    reading: try store.queue.copy("", to: path) { _, _ in
                        errno = ENOTSUP
                        return -1
                    })
            }
            let late = Self.take(5, at: Self.day.addingTimeInterval(3))
            try store.save(late, audioData: Data([2]))
            try store.update(id: kept.id, finalText: "changed")
            try store.delete(id: goneText.id)
            try store.delete(id: goneAudio.id)
            try store.deleteMeeting(id: call.meeting.id)
            try store.addWord("Grask")

            let folder = try Exporter(store: store).exportAll(to: out, from: moment)

            let takes = try Exporter.decoder.decode(
                [TakeRecord].self, from: Self.read("takes.json", in: folder))
            #expect(takes.map(\.id) == [kept.id])
            #expect(takes.map(\.finalText) == [kept.finalText])
            let meetings = try Exporter.decoder.decode(
                [StoredMeeting].self, from: Self.read("meetings.json", in: folder))
            #expect(meetings == [call])
            let dictionary = try Exporter.decoder.decode(
                Vocabulary.self, from: Self.read("dictionary.json", in: folder))
            #expect(dictionary.words == ["Vorrel"])
            #expect(try store.take(id: late.id) != nil)
            #expect(throws: (any Error).self) { try moment.addWord("Tarn") }
        }
    }

    static func whenTheFirstTakeIsRead(
        from moment: TakeStore, _ act: @escaping () throws -> Void
    ) throws {
        var acted = false
        try moment.queue.read { db in
            db.trace { event in
                guard !acted, "\(event)".contains("FROM \"takes\" WHERE") else { return }
                acted = true
                do { try act() } catch { Issue.record(error) }
            }
        }
    }

    static func saveTakes(_ count: Int, in store: TakeStore) throws -> [UUID] {
        try (0..<count).map { index in
            let record = take(index, at: day.addingTimeInterval(-Double(index)))
            try store.save(record, audioData: index == count - 1 ? Data([1]) : nil)
            return record.id
        }
    }

    @Test func deletesDuringTheExportLeaveOutTheTakeAndKeepTheMeeting() throws {
        try Self.withStore { store, out in
            let ids = try Self.saveTakes(120, in: store)
            let call = Self.meeting(4, at: Self.day)
            try store.restore(call)
            let moment = try store.moment()
            try Self.whenTheFirstTakeIsRead(from: moment) {
                #expect(try Self.files(in: out).count == 1, "the export is running")
                try store.delete(id: ids[119])
                try store.deleteMeeting(id: call.meeting.id)
            }
            let folder = try Exporter(store: store).exportAll(to: out, from: moment)
            let takes = try Exporter.decoder.decode(
                [TakeRecord].self, from: Self.read("takes.json", in: folder))
            #expect(takes.map(\.id) == Array(ids.dropLast()))
            let meetings = try Exporter.decoder.decode(
                [StoredMeeting].self, from: Self.read("meetings.json", in: folder))
            #expect(meetings == [call])
            #expect(try store.takes(limit: 1000).count == 119)
        }
    }

    @Test func closingTheStoreDuringTheExportEndsItAndLeavesNothing() throws {
        try Self.withStore { store, out in
            _ = try Self.saveTakes(120, in: store)
            let moment = try store.moment()
            try Self.whenTheFirstTakeIsRead(from: moment) { try store.close() }
            #expect(throws: TakeStoreError.closed) {
                try Exporter(store: store).exportAll(to: out, from: moment)
            }
            #expect(try Self.files(in: out).isEmpty)
        }
    }

    @Test func aWriteThatFailsDuringTheExportLeavesNothing() throws {
        try Self.withStore { store, out in
            let ids = try Self.saveTakes(120, in: store)
            let moment = try store.moment()
            try Self.whenTheFirstTakeIsRead(from: moment) {
                let staging = try #require(try Self.files(in: out).first)
                try FileManager.default.createDirectory(
                    at: out.appending(path: "\(staging)/\(ids[119].uuidString).m4a/in the way"),
                    withIntermediateDirectories: true)
            }
            #expect(throws: CocoaError.self) {
                try Exporter(store: store).exportAll(to: out, from: moment)
            }
            #expect(try Self.files(in: out).isEmpty)
        }
    }

    @Test func aMeetingThatCannotBeReadMidwayLeavesNoPartialExport() throws {
        try Self.withStore { store, out in
            let old = Self.meeting(4, at: Self.day)
            try store.restore(Self.meeting(8, at: Self.day.addingTimeInterval(10)))
            try store.restore(old)
            try store.queue.write { db in
                try db.execute(
                    sql: "UPDATE meetings SET state = 'someday' WHERE id = ?",
                    arguments: [old.meeting.id.uuidString])
            }
            #expect(throws: TakeStoreError.self) { try Exporter(store: store).exportAll(to: out) }
            #expect(try Self.files(in: out).isEmpty)
        }
    }

    @Test func aWriteTheDiskRefusesThrows() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "array.json")
            try Data().write(to: url)
            var array = JSONArrayFile<Int>(
                writingTo: try FileHandle(forReadingFrom: url), encoder: Exporter.encoder)
            #expect(throws: (any Error).self) { try array.append([1]) }
            #expect(throws: (any Error).self) { try array.finish() }
        }
    }

    @Test func fixesOfMoreTakesThanAQueryHasVariablesKeepTheirOrder() throws {
        try Self.withStore { store, _ in
            let ids = (0..<100_000).map { _ in UUID() }
            let marks = Array(repeating: "?", count: ids.count).joined(separator: ", ")
            let refusal = #expect(throws: DatabaseError.self) {
                try store.queue.read { db in
                    _ = try db.makeStatement(
                        sql: "SELECT * FROM fix_outcomes WHERE takeID IN (\(marks))")
                }
            }
            #expect(refusal?.message == "too many SQL variables")
            var outcomes: [FixOutcome] = []
            var pending: [PendingFix] = []
            for (place, index) in [99_999, 0, 33_000, 5, 20_000, 0].enumerated() {
                let at = Self.day.addingTimeInterval(Double(place / 2))
                outcomes.append(
                    FixOutcome(
                        takeID: ids[index], kind: .learned, pasted: "plim \(place)",
                        typed: "Plym", at: at))
                pending.append(
                    PendingFix(
                        heard: "plim \(place)", written: "Plym", takeID: ids[index], at: at))
            }
            for outcome in outcomes { try store.recordFixOutcome(outcome) }
            for fix in pending { try store.recordPendingFix(fix) }
            try store.recordFixOutcome(
                FixOutcome(
                    takeID: UUID(), kind: .learned, pasted: "other", typed: "Other", at: Self.day))
            #expect(try store.fixOutcomes(takes: ids) == outcomes)
            #expect(try store.pendingFixes(takes: ids) == pending)
        }
    }
}
