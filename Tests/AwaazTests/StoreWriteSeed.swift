import AwaazCore
import AwaazTestSupport
import Darwin
import Foundation
import GRDB
import Synchronization

@testable import Awaaz
@testable import AwaazStore

nonisolated extension StoreWriteKit {
    static func seed(_ count: Int, in folder: URL, pragmas: [String]) throws -> Seeded {
        let key = DataKey.random()
        StoreTrial.pragmas.withLock { $0 = pragmas }
        let store = try TakeStore(
            directory: folder, custody: InMemoryKeyCustody(key: key), sweepsAudio: false)
        let now = Date.now
        let takes = try seedTakes(count, into: store, now: now)
        let meetings = try seedMeetings(
            count == 100_000 ? 300 : count == 40_000 ? 200 : 10, lines: 600, into: store, now: now)
        try store.close()
        return Seeded(folder: folder, key: key, now: now, takes: takes, meetings: meetings)
    }

    static func seedTakes(_ count: Int, into store: TakeStore, now: Date) throws -> [UUID] {
        let ids = (0..<count).map { _ in UUID() }
        let templates = try (0..<100).map { try TakeRow(take(at: now, index: $0), createdAt: now) }
        let start = now.timeIntervalSinceReferenceDate
        try store.queue.write { db in
            for index in stride(from: count - 1, through: 0, by: -1) {
                var row = templates[index % templates.count]
                row.id = ids[index].uuidString
                row.startedAt = start - Double(index + 1) * spacing
                row.createdAt = row.startedAt + 20
                try row.insert(db)
            }
            for index in 0..<300 {
                try db.execute(
                    sql: """
                        INSERT INTO replacements (spoken, written, origin, createdAt)
                        VALUES (?, ?, ?, 0)
                        """,
                    arguments: [
                        "heard \(index)", "Written \(index)", index % 2 == 0 ? "typed" : "learned",
                    ])
                try db.execute(
                    sql: "INSERT INTO vocabulary_words (word, origin) VALUES (?, 'typed')",
                    arguments: ["Word\(index)"])
                try db.execute(
                    sql:
                        "INSERT INTO pending_fixes (heard, written, takeID, at) VALUES (?, ?, ?, ?)",
                    arguments: ["plim \(index)", "Plym", ids[index % count].uuidString, start])
            }
        }
        return ids
    }

    static let vocabulary = [
        "plim", "the", "vorrel", "and", "grask", "it", "twice", "before", "a", "munted", "sollow",
        "reaches", "every", "tarn", "with", "no", "drellick", "left", "over", "so", "we", "can",
        "bring", "that", "forward", "to", "next", "week", "wendle", "agrees",
    ]

    static func text(_ index: Int, words: Int = 24) -> String {
        (0..<words).map { vocabulary[(index &* 7 &+ $0 &* (index % 11 + 1)) % vocabulary.count] }
            .joined(separator: " ")
    }

    static func meetingWords(_ index: Int, at start: Double) -> [MeetingWord] {
        text(index).split(separator: " ").enumerated().map {
            MeetingWord(
                text: String($1), start: start + Double($0) * 0.3,
                end: start + Double($0) * 0.3 + 0.2)
        }
    }

    static func take(at date: Date, index: Int, audioPath: String? = nil) -> TakeRecord {
        let seconds = 3 + index % 25
        let raw = text(index, words: seconds * 5 / 2)
        let final = raw.prefix(1).uppercased() + raw.dropFirst() + "."
        return TakeRecord(
            startedAt: date, durationMs: seconds * 1000, rawText: raw, finalText: final,
            mode: .dictate, appBundleID: "com.example.notes", appName: "Notes",
            windowTitle: "Untitled", audioPath: audioPath,
            receipt: Receipt(
                appName: "Notes", bundleID: "com.example.notes", text: final, insertedAt: date),
            levels: (0..<(seconds * 12)).map { UInt8(($0 * 37 + index) % 200) },
            microphone: "Desk Microphone", microphoneTransport: "usb",
            words: raw.split(separator: " ").enumerated().map { place, word in
                HeardWord(
                    text: String(word), start: Double(place) * 0.4,
                    end: Double(place) * 0.4 + 0.24, confidence: place % 4 == 1 ? 0.412 : 0.987,
                    alternatives: place % 4 == 1
                        ? [HeardWord.Alternative(text: String(word) + "s", score: 0.305)] : [])
            })
    }

    static let insertLine = """
        INSERT INTO meeting_lines
            (meetingID, track, speakerID, startSeconds, endSeconds, heard, text, words)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """

    static func seedMeetings(
        _ count: Int, lines: Int, into store: TakeStore, now: Date
    ) throws -> [UUID] {
        let ids = (0..<count).map { _ in UUID() }
        let words = try (0..<100).map { try MeetingLineRow.data(meetingWords($0, at: 1000)) }
        let texts = (0..<lines).map { text($0) }
        let voice = (0..<256).map { Float(($0 * 37) % 100) / 100 - 0.5 }
        try store.queue.write { db in
            let insert = try db.makeStatement(sql: insertLine)
            for index in stride(from: count - 1, through: 0, by: -1) {
                let id = ids[index]
                let started = now.addingTimeInterval(-Double(index) * 28_800 - 3600)
                let meeting = MeetingRecord(
                    id: id, startedAt: started,
                    endedAt: index == 0 ? nil : started.addingTimeInterval(3000),
                    title: "Plan \(index)", appBundleID: "com.example.call", appName: "Call",
                    state: index == 0 ? .recording : .ready, locale: "en-US")
                try MeetingRow(meeting).insert(db)
                let speakers = (1...5).map {
                    MeetingSpeakerRecord(
                        label: $0, name: $0 < 4 ? "Wendle \($0)" : nil,
                        nameSource: $0 < 4 ? .meet : nil, voice: voice, speech: 300)
                }
                for speaker in speakers {
                    try MeetingSpeakerRow(speaker, meetingID: id).insert(db)
                }
                let key = id.uuidString
                let voices = speakers.map(\.id.uuidString)
                for line in 0..<lines {
                    let you = line % 3 == 0
                    try insert.execute(arguments: [
                        key, you ? "you" : "call",
                        you ? nil : voices[line % 5], Double(line) * 5,
                        Double(line) * 5 + 4.5, texts[line], texts[line], words[line % 100],
                    ])
                }
            }
        }
        return ids
    }
}

@MainActor final class StoreVolume {
    let folder: URL
    let mount: URL
    private var image: URL { folder.appending(path: "bench.sparseimage") }

    init() async throws {
        folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-\(UUID().uuidString)")
        mount = folder.appending(path: "volume")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try await Self.run(
            "/usr/bin/hdiutil",
            [
                "create", "-size", "14g", "-type", "SPARSE", "-fs", "APFS", "-volname",
                "storebench", image.path(percentEncoded: false),
            ])
        try await attach()
    }

    func goCold() async throws {
        for attempt in 1...10 {
            do {
                try await Self.run(
                    "/usr/bin/hdiutil", ["detach", "-force", mount.path(percentEncoded: false)])
                break
            } catch {
                if !isMounted { break }
                guard attempt < 10 else { throw error }
                try await Task.sleep(for: .seconds(1))
            }
        }
        try await Self.run("/usr/bin/sudo", ["-n", "/usr/sbin/purge"])
        try await attach()
    }

    private var isMounted: Bool {
        var inner = stat()
        var outer = stat()
        return stat(mount.path(percentEncoded: false), &inner) == 0
            && stat(folder.path(percentEncoded: false), &outer) == 0 && inner.st_dev != outer.st_dev
    }

    func remove() async {
        try? await Self.run(
            "/usr/bin/hdiutil", ["detach", "-force", mount.path(percentEncoded: false)])
        try? FileManager.default.removeItem(at: folder)
    }

    private func attach() async throws {
        try await Self.run(
            "/usr/bin/hdiutil",
            [
                "attach", "-nobrowse", "-mountpoint", mount.path(percentEncoded: false),
                image.path(percentEncoded: false),
            ])
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        let done = try await ChildProcess.run(URL(filePath: tool), arguments)
        guard done.succeeded else { throw ChildProcess.Failed(done) }
    }
}
