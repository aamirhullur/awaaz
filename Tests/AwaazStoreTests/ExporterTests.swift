import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

@Suite struct ExporterTests {
    @Test func writesJSONAndDecryptedAudioIntoADatedFolder() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let plain = randomBytes(700)
            let audioURL = directory.appending(path: "take.m4a")
            try plain.write(to: audioURL)
            let receipt = Receipt(
                appName: "Notes", bundleID: "com.apple.Notes", text: "Hello.",
                insertedAt: Date(timeIntervalSinceReferenceDate: 780_000_003.5), anchorCaret: 6)
            let spoken = TakeRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000.25), durationMs: 900,
                rawText: "hello", finalText: "Hello.", mode: .rewrite(selection: "hi"),
                appBundleID: "com.apple.Notes", appName: "Notes", windowTitle: "Untitled",
                receipt: receipt, liveText: "Hello.", microphone: "AirPods Pro",
                microphoneTransport: "bluetooth", bridgedMs: 700)
            let silent = TakeRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 780_000_010), durationMs: 300,
                rawText: "raw", finalText: "raw", mode: .raw)
            try store.save(spoken, audio: audioURL)
            try store.save(silent, audio: nil)

            let date = Date(timeIntervalSinceReferenceDate: 780_000_000)
            let folder = try Exporter(store: store).export(
                ids: [spoken.id, silent.id], to: directory.appending(path: "out"), date: date)
            #expect(folder.lastPathComponent == Exporter.folderName(for: date))
            #expect(
                folder.lastPathComponent.wholeMatch(of: /\d{4}-\d{2}-\d{2}-awaaz-export/) != nil)
            let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path()))
            #expect(files == ["takes.json", "\(spoken.id.uuidString).m4a"])
            #expect(
                try Data(contentsOf: folder.appending(path: "\(spoken.id.uuidString).m4a")) == plain
            )

            let json = try Data(contentsOf: folder.appending(path: "takes.json"))
            let decoded = try Exporter.decoder.decode([TakeRecord].self, from: json)
            var expected = spoken
            expected.audioPath = TakeStore.audioPath(for: spoken.id)
            #expect(decoded == [expected, silent])
            #expect(String(decoding: json, as: UTF8.self).contains("\"insertedAt\" : \"2025-"))
            #expect(String(decoding: json, as: UTF8.self).contains("\"liveText\" : \"Hello.\""))
            #expect(
                String(decoding: json, as: UTF8.self).contains("\"microphone\" : \"AirPods Pro\""))
            #expect(String(decoding: json, as: UTF8.self).contains("\"bridgedMs\" : 700"))
        }
    }

    @Test func anUnknownIdThrowsBeforeWritingAnything() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let record = TakeRecord(
                startedAt: .now, durationMs: 1, rawText: "a", finalText: "a", mode: .dictate)
            try store.save(record, audio: nil)
            let out = directory.appending(path: "out")
            let missing = UUID()
            #expect(throws: TakeStoreError.notFound(missing)) {
                try Exporter(store: store).export(ids: [record.id, missing], to: out)
            }
            #expect(!FileManager.default.fileExists(atPath: out.path()))
        }
    }

    @Test func aFailedExportRemovesThePartialFolder() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let first = TakeRecord(
                startedAt: .now, durationMs: 1, rawText: "a", finalText: "a", mode: .dictate)
            let second = TakeRecord(
                startedAt: .now, durationMs: 1, rawText: "b", finalText: "b", mode: .dictate)
            try store.save(first, audioData: Data([1]))
            try store.save(second, audioData: Data([2]))
            try FileManager.default.removeItem(
                at: store.directory.appending(path: TakeStore.audioPath(for: second.id)))

            let out = directory.appending(path: "out")
            #expect(throws: (any Error).self) {
                try Exporter(store: store).export(ids: [first.id, second.id], to: out)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: out.path()).isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func onlyExportAllIncludesPendingFixesFromPrunedTakes(exportAll: Bool) throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let day = Date(timeIntervalSinceReferenceDate: 780_000_000)
            let old = TakeRecord(
                startedAt: day.addingTimeInterval(-86_400), durationMs: 1,
                rawText: "other", finalText: "other", mode: .dictate)
            let record = TakeRecord(
                startedAt: day, durationMs: 1, rawText: "a", finalText: "a", mode: .dictate)
            try store.save(old, audio: nil)
            try store.save(record, audio: nil)
            try store.addWord("Awaaz")
            try store.learnReplacement(
                Replacement(spoken: "etme", written: "Aetme"), appName: "Slack",
                takeID: record.id, at: day)
            let pending = PendingFix(
                heard: "kona base", written: "Konabase", takeID: record.id, at: day)
            let retained = PendingFix(
                heard: "other", written: "Other", takeID: old.id, at: old.startedAt)
            try store.recordPendingFix(pending)
            try store.recordPendingFix(retained)
            let outcome = FixOutcome(
                takeID: record.id, kind: .addedWord, pasted: "Mark", typed: "Marc",
                spoken: "Mark", written: "Marc", range: 0..<4, at: day)
            try store.recordFixOutcome(outcome)
            #expect(try store.deleteTakes(startedBefore: day) == 1)
            #expect(try store.take(id: old.id) == nil)
            #expect(try store.pendingFixes() == [retained, pending])

            let exporter = Exporter(store: store)
            let takesOnly = try exporter.export(
                ids: [record.id], to: directory.appending(path: "takes"))
            #expect(
                try FileManager.default.contentsOfDirectory(atPath: takesOnly.path())
                    == ["takes.json"])
            let destination = directory.appending(path: "all")
            let folder =
                if exportAll { try exporter.exportAll(to: destination) } else {
                    try exporter.export(
                        ids: [record.id], to: destination, includingDictionary: true)
                }
            let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path()))
            let expectedFiles: Set<String> = ["takes.json", "dictionary.json", "fixes.json"]
            #expect(files == (exportAll ? expectedFiles.union(["meetings.json"]) : expectedFiles))
            let dictionary = try Exporter.decoder.decode(
                Vocabulary.self, from: Data(contentsOf: folder.appending(path: "dictionary.json")))
            #expect(dictionary == (try store.vocabulary()))
            let fixes = try Exporter.decoder.decode(
                Exporter.Fixes.self, from: Data(contentsOf: folder.appending(path: "fixes.json")))
            #expect(
                fixes
                    == Exporter.Fixes(
                        replacements: try store.replacementRecords(),
                        pending: exportAll ? [retained, pending] : [pending], outcomes: [outcome]))
        }
    }

    @Test func exportAllLeavesOutATakeDeletedAfterItsSnapshot() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let kept = TakeRecord(
                startedAt: .now, durationMs: 1, rawText: "a", finalText: "a", mode: .dictate)
            let gone = TakeRecord(
                startedAt: .now.addingTimeInterval(-60), durationMs: 1, rawText: "b",
                finalText: "b", mode: .dictate)
            try store.save(kept, audio: nil)
            try store.save(gone, audioData: Data([1, 2, 3]))
            let snapshot = try store.exportSnapshot()
            try store.delete(id: gone.id)

            let folder = try Exporter(store: store).exportAll(
                to: directory.appending(path: "out"), snapshot: snapshot)

            let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path()))
            #expect(files == ["takes.json", "dictionary.json", "fixes.json", "meetings.json"])
            let takes = try Exporter.decoder.decode(
                [TakeRecord].self, from: Data(contentsOf: folder.appending(path: "takes.json")))
            #expect(takes.map(\.id) == [kept.id])
        }
    }

    @Test func exportAllCarriesANameThePersonGaveAVoice() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let meeting = MeetingRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000),
                endedAt: Date(timeIntervalSinceReferenceDate: 780_000_600), state: .ready,
                locale: "en-US")
            try store.createMeeting(meeting)
            try store.appendLine(
                to: meeting.id, track: .call, start: 1, end: 2, heard: "hi", text: "Hi.")
            let priya = try store.nameUnsortedLines(of: meeting.id, track: .call, to: "Priya")

            let folder = try Exporter(store: store).export(
                ids: [], to: directory.appending(path: "all"), includingDictionary: true,
                includingMeetings: true, date: meeting.startedAt)

            let json = try Data(contentsOf: folder.appending(path: "meetings.json"))
            let exported = try #require(
                try Exporter.decoder.decode([StoredMeeting].self, from: json).first)
            #expect(
                exported.speakers == [
                    MeetingSpeakerRecord(id: priya, label: 1, name: "Priya", nameSource: .person)
                ])
            #expect(exported.lines.map(\.speakerID) == [priya])
        }
    }

    @Test func exportAllWritesEveryMeetingAsTextBesideTheTakes() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let take = TakeRecord(
                startedAt: .now, durationMs: 1, rawText: "a", finalText: "a", mode: .dictate)
            try store.save(take, audio: nil)
            let you = MeetingSpeakerRecord(label: 1, name: "Robin", nameSource: .you)
            let older = MeetingRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000),
                endedAt: Date(timeIntervalSinceReferenceDate: 780_001_800), title: "Standup",
                appBundleID: "us.zoom.xos", appName: "zoom.us", state: .ready, locale: "en-US")
            let newer = MeetingRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 780_090_000), locale: "en-GB")
            try store.createMeeting(older, speakers: [you])
            try store.createMeeting(newer)
            let words = [MeetingWord(text: "hello", start: 1.5, end: 1.875)]
            let line = try store.appendLine(
                to: older.id, track: .you, speakerID: you.id, start: 1.5, end: 1.875,
                heard: "hello", text: "Hello.", words: words)
            let names = [MeetingName(name: "Priya", source: .invite)]
            let marks = [SpeakingMark(name: "Priya", start: 4, end: 9.25)]
            try store.addMeetingNames(names, to: older.id)
            try store.addSpeakingMarks(marks, to: older.id)
            try store.addBookmark(at: 7.25, to: older.id)

            let exporter = Exporter(store: store)
            let takesOnly = try exporter.export(
                ids: [take.id], to: directory.appending(path: "takes"), includingDictionary: true)
            #expect(
                !FileManager.default.fileExists(
                    atPath: takesOnly.appending(path: "meetings.json").path()))
            let folder = try exporter.export(
                ids: [take.id], to: directory.appending(path: "all"), includingDictionary: true,
                includingMeetings: true, date: older.startedAt)
            let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path()))
            #expect(files == ["takes.json", "dictionary.json", "fixes.json", "meetings.json"])
            let json = try Data(contentsOf: folder.appending(path: "meetings.json"))
            let meetings = try Exporter.decoder.decode([StoredMeeting].self, from: json)
            #expect(
                meetings == [
                    StoredMeeting(
                        meeting: newer, speakers: [], lines: [], names: [], marks: []),
                    StoredMeeting(
                        meeting: older, speakers: [you],
                        lines: [
                            MeetingLineRecord(
                                id: line, track: .you, speakerID: you.id, start: 1.5,
                                end: 1.875, heard: "hello", text: "Hello.", words: words)
                        ], names: names, marks: marks, bookmarks: [7.25]),
                ])
            let text = String(decoding: json, as: UTF8.self)
            #expect(text.contains("\"startedAt\" : \"2025-"))
            #expect(text.contains("\"text\" : \"Hello.\""))

            let selected = try exporter.export(
                ids: [take.id], to: folder.deletingLastPathComponent(), date: older.startedAt)
            #expect(selected != folder)
            #expect(
                try FileManager.default.contentsOfDirectory(atPath: selected.path()) == [
                    "takes.json"
                ])
            #expect(try Data(contentsOf: folder.appending(path: "meetings.json")) == json)
        }
    }
}
