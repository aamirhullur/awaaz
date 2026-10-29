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

    @Test func exportAllAddsTheDictionaryAndTheFixesItLearnedFrom() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let record = TakeRecord(
                startedAt: .now, durationMs: 1, rawText: "a", finalText: "a", mode: .dictate)
            try store.save(record, audio: nil)
            let day = Date(timeIntervalSinceReferenceDate: 780_000_000)
            try store.addWord("Awaaz")
            try store.learnReplacement(
                Replacement(spoken: "edne", written: "Aedne"), appName: "Slack",
                takeID: record.id, at: day)
            let pending = PendingFix(
                heard: "supa base", written: "Supabase", takeID: record.id, at: day)
            try store.recordPendingFix(pending)
            let outcome = FixOutcome(
                takeID: record.id, kind: .addedWord, pasted: "Mark", typed: "Marc",
                spoken: "Mark", written: "Marc", range: 0..<4, at: day)
            try store.recordFixOutcome(outcome)

            let exporter = Exporter(store: store)
            let takesOnly = try exporter.export(
                ids: [record.id], to: directory.appending(path: "takes"))
            #expect(
                try FileManager.default.contentsOfDirectory(atPath: takesOnly.path())
                    == ["takes.json"])
            let folder = try exporter.export(
                ids: [record.id], to: directory.appending(path: "all"), includingDictionary: true)
            let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path()))
            #expect(files == ["takes.json", "dictionary.json", "fixes.json"])
            let dictionary = try Exporter.decoder.decode(
                Vocabulary.self, from: Data(contentsOf: folder.appending(path: "dictionary.json")))
            #expect(dictionary == (try store.vocabulary()))
            let fixes = try Exporter.decoder.decode(
                Exporter.Fixes.self, from: Data(contentsOf: folder.appending(path: "fixes.json")))
            #expect(
                fixes
                    == Exporter.Fixes(
                        replacements: try store.replacementRecords(), pending: [pending],
                        outcomes: [outcome]))
        }
    }
}
