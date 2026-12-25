import AwaazCore
import AwaazRemote
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct NetworkMeetingReadBenchmark {
    static let words = "the plan is to move the release to monday and tell the team before lunch"

    static func say(_ name: String, _ count: Int = 7, _ body: () throws -> Void) rethrows {
        let clock = ContinuousClock()
        var times: [Double] = []
        for _ in 0..<count {
            let (seconds, attoseconds) = try clock.measure(body).components
            times.append(Double(seconds) * 1000 + Double(attoseconds) / 1e15)
        }
        times.sort()
        print(
            "BENCH \(name): median \(String(format: "%.3f", times[count / 2])) ms worst \(String(format: "%.3f", times[count - 1])) ms"
        )
    }

    static func meeting(_ index: Int, lines count: Int) -> StoredMeeting {
        let began = Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 7200)
        let speakers = (1...5).map { MeetingSpeakerRecord(label: $0) }
        let spoken = words.split(separator: " ").enumerated().map {
            MeetingWord(text: String($1), start: Double($0) * 0.2, end: Double($0) * 0.2 + 0.2)
        }
        return StoredMeeting(
            meeting: MeetingRecord(
                id: UUID(), startedAt: began, endedAt: began + Double(count) * 4,
                appBundleID: "com.example.parley", appName: "Parley", state: .ready,
                locale: "en_US"),
            speakers: speakers,
            lines: (0..<count).map { line in
                MeetingLineRecord(
                    id: Int64(index) * 100_000 + Int64(line) + 1,
                    track: line.isMultiple(of: 3) ? .you : .call,
                    speakerID: speakers[line % 5].id, start: Double(line) * 4,
                    end: Double(line) * 4 + 3.5, heard: words, text: "\(words) \(line)",
                    words: spoken)
            }, names: [], marks: [], bookmarks: [7.5, 60, 300])
    }

    @Test func theAppsAnswer() throws {
        for (order, count) in [900, 1800, 3600, 14400].enumerated() {
            let folder = FileManager.default.temporaryDirectory.appending(
                path: "awaaz-bench-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
            let stored = Self.meeting(order, lines: count)
            try store.restore(stored)
            let id = stored.meeting.id
            try Self.say("\(count) lines, store reads the meeting") {
                _ = try store.meeting(id: id)
            }
            for format in [MeetingFormat.lines, .markdown] {
                try Self.say("\(count) lines, app answers show as \(format)") {
                    _ = try MeetingReply.reply(to: .show(.id(id), format), from: store)
                }
            }
        }
    }

    @Test func theList() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        for index in 0..<400 { try store.restore(Self.meeting(index, lines: 200)) }
        for limit in [1, 20, 200, 400] {
            try Self.say("app answers list of \(limit) from 400 meetings of 200 lines") {
                _ = try MeetingReply.reply(to: .list(limit: limit), from: store)
            }
        }
    }

    @Test func oneVoiceTalkingOn() throws {
        for count in [900, 1800, 3600, 7200, 14400] {
            for ending in ["", "."] {
                let lines = (0..<count).map { line in
                    MeetingLineRecord(
                        id: Int64(line) + 1, track: .call, start: Double(line) * 4,
                        end: Double(line) * 4 + 3.5, heard: Self.words,
                        text: Self.words + ending)
                }
                let transcript = MeetingTranscript(
                    meeting: Self.meeting(0, lines: 1).meeting, speakers: [], lines: lines)
                let name =
                    "\(count) lines of one voice, \(ending.isEmpty ? "no" : "with") full stops"
                var turns = 0
                Self.say("\(name), turns today", 5) {
                    turns = MeetingConversation(transcript).turns.count
                }
                var joined = 0
                Self.say("\(name), candidate: lines appended in place", 5) {
                    joined = Self.appended(lines)
                }
                #expect(joined == turns)
            }
        }
    }

    static func appended(_ lines: [MeetingLineRecord]) -> Int {
        var turns: [[MeetingLineRecord]] = []
        for line in lines {
            if let last = turns.last?.last, let start = turns.last?.first?.start,
                last.end - start < MeetingConversation.paragraphLength
                    || !MeetingConversation.endsASentence(last.text)
            {
                turns[turns.count - 1].append(line)
            } else {
                turns.append([line])
            }
        }
        return turns.count
    }
}
