import AppKit
import AwaazCore
import Darwin
import GRDB
import SwiftUI
import Testing

@testable import Awaaz
@testable import AwaazStore

extension OffscreenUI {
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct MeetingsLayoutBenchmark {
        static let size = CGSize(width: 1340, height: 780)

        @Test(arguments: [3, 8]) func meetings(hours: Int) async throws {
            let name = "layout, 200 meetings of 560 lines, \(hours) h call"
            try await UIWorld.run(seeded: false) { world in
                let store = world.store
                try BenchSeed.meetings(200, lines: 560, into: store)
                let lines = hours * 750
                let live = try BenchSeed.meeting(
                    lines: lines, start: UIWorld.now.addingTimeInterval(-Double(hours) * 3600),
                    live: true, into: store)
                let model = world.appState.transcripts
                model.reload()
                let finished = try #require(model.rows.last?.id)
                world.appState.page = .meetings
                try await Offscreen.hostAsync(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    Self.turn(host)
                    var next = lines
                    @MainActor func say(_ screen: String) async throws {
                        var layouts: [BenchCost] = []
                        var whole: [BenchCost] = []
                        for _ in 0..<20 {
                            try BenchSeed.append(next, to: live, in: store)
                            next += 1
                            let start = BenchCost.now()
                            await model.refresh()
                            let read = BenchCost.now()
                            Self.turn(host)
                            layouts.append(read.elapsed())
                            whole.append(start.elapsed())
                        }
                        BenchCost.report("\(name), line, \(screen), layout on main", layouts)
                        BenchCost.report("\(name), line, \(screen), stored to laid out", whole)
                    }
                    try await say("list on screen")
                    for (kind, id) in [("live", live), ("finished", finished)] {
                        var reads: [BenchCost] = []
                        var opens: [BenchCost] = []
                        for _ in 0..<5 {
                            model.close()
                            Self.turn(host)
                            let start = BenchCost.now()
                            model.open(id)
                            reads.append(start.elapsed())
                            Self.turn(host)
                            opens.append(start.elapsed())
                        }
                        BenchCost.report("\(name), click the \(kind) one, model", reads)
                        BenchCost.report("\(name), click the \(kind) one, to laid out", opens)
                    }
                    model.open(live)
                    Self.turn(host)
                    try await say("call on screen")

                    model.close()
                    Self.turn(host)
                    try await Task.sleep(for: .milliseconds(500))
                    let elsewhere = try BenchSeed.meeting(
                        lines: 1, start: UIWorld.now, live: false, into: store)
                    model.open(finished)
                    for _ in 0..<20 {
                        Self.turn(host)
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    print(
                        "BENCH \(name), a click also refreshes the list: \(model.rows.contains { $0.id == elsewhere })"
                    )
                }
            }
        }

        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }
    }
}

private nonisolated struct BenchCost {
    let ms: Double
    let instructions: UInt64

    struct Start {
        let time: ContinuousClock.Instant
        let instructions: UInt64

        func elapsed() -> BenchCost {
            let (seconds, attoseconds) = (ContinuousClock.now - time).components
            return BenchCost(
                ms: Double(seconds) * 1000 + Double(attoseconds) / 1e15,
                instructions: BenchCost.count() - instructions)
        }
    }

    static func now() -> Start {
        Start(time: ContinuousClock.now, instructions: count())
    }

    static func of(_ body: () throws -> Void) rethrows -> BenchCost {
        let start = now()
        try body()
        return start.elapsed()
    }

    static func samples(_ count: Int, _ body: () throws -> Void) rethrows -> [BenchCost] {
        try (0..<count).map { _ in try of(body) }
    }

    static func report(_ name: String, _ costs: [BenchCost]) {
        let sorted = costs.map(\.ms).sorted()
        let work = costs.map(\.instructions).sorted()
        guard let worst = sorted.last else { return }
        print(
            "BENCH \(name): "
                + String(
                    format: "median %.2f ms, worst %.2f ms, median %.1f M instructions, n=%d",
                    sorted[sorted.count / 2], worst, Double(work[work.count / 2]) / 1e6,
                    sorted.count))
    }

    private static func count() -> UInt64 {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_instructions : 0
    }
}

private nonisolated enum BenchSeed {
    static let now: Date = {
        let components = DateComponents(year: 2026, month: 10, day: 6, hour: 18, minute: 30)
        return Calendar.current.date(from: components) ?? .distantPast
    }()

    static let vocabulary = [
        "the", "and", "we", "should", "look", "at", "this", "again", "before", "Friday", "because",
        "report", "draft", "table", "number", "window", "list", "change", "small", "first", "then",
        "send", "note", "about", "plan", "river", "garden", "morning", "slowly", "paper", "green",
        "every", "other", "week", "could", "move", "it", "back", "to", "Thursday", "open", "page",
    ]

    static func sentence(_ seed: Int, words: Int) -> String {
        var state = UInt64(truncatingIfNeeded: seed) &* 6_364_136_223_846_793_005 &+ 1_442_695_040
        var picked: [String] = []
        for _ in 0..<words {
            state = state &* 6_364_136_223_846_793_005 &+ 1_013_904_223
            picked.append(vocabulary[Int((state >> 33) % UInt64(vocabulary.count))])
        }
        if seed % 10 == 0 { picked[words / 2] = "meeting" }
        return picked.joined(separator: " ") + "."
    }

    static func meetings(_ count: Int, lines: Int, into store: TakeStore) throws {
        for age in (0..<count).reversed() {
            let start = now.addingTimeInterval(-86400 - Double(age) * 14400)
            _ = try meeting(lines: lines, start: start, live: false, into: store)
        }
    }

    static func meeting(lines: Int, start: Date, live: Bool, into store: TakeStore) throws -> UUID {
        let record = MeetingRecord(
            startedAt: start, endedAt: live ? nil : start.addingTimeInterval(Double(lines) * 4.8),
            appBundleID: "com.example.calls", appName: "Calls", state: live ? .recording : .ready,
            locale: "en_US")
        let speakers = [
            MeetingSpeakerRecord(label: 1, name: "You", nameSource: .you),
            MeetingSpeakerRecord(label: 2, name: "Ada", nameSource: .person),
            MeetingSpeakerRecord(label: 3),
        ]
        try store.queue.write { db in
            try MeetingRow(record).insert(db)
            for speaker in speakers {
                try MeetingSpeakerRow(speaker, meetingID: record.id).insert(db)
            }
            for index in 0..<lines {
                try insert(
                    index, of: record.id, speaker: speakers[index / 4 % 3].id,
                    rare: index == lines * 95 / 100, db)
            }
        }
        return record.id
    }

    static func append(_ index: Int, to meeting: UUID, in store: TakeStore) throws {
        try store.queue.write { db in
            try insert(index, of: meeting, speaker: nil, rare: false, db)
        }
    }

    private static func insert(
        _ index: Int, of meeting: UUID, speaker: UUID?, rare: Bool, _ db: Database
    ) throws {
        let text = sentence(index, words: 12) + (rare ? " It is on the quarterdeck." : "")
        let start = Double(index) * 4.8
        var place = Int(start * 1000)
        let words = text.split(separator: " ").map { word in
            place += 380
            return "\"\(word)\",\(place - 380),\(place - 40)"
        }
        try db.execute(
            sql: """
                INSERT INTO meeting_lines
                    (meetingID, track, speakerID, startSeconds, endSeconds, heard, text, words)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                meeting.uuidString, index / 4 % 3 == 0 ? "you" : "call", speaker?.uuidString, start,
                start + 4.6, text.lowercased(), text,
                Data("[\(words.joined(separator: ","))]".utf8),
            ])
    }

}
