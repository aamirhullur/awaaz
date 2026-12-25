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
    struct PagesBenchmark {
        static let size = CGSize(width: 1340, height: 780)

        @Test(arguments: [2_000, 36_000, 150_000]) func takes(count: Int) async throws {
            let name = "takes \(count)"
            try await UIWorld.run(seeded: false) { world in
                let store = world.store
                let seeded = try BenchCost.of { try BenchSeed.takes(count, into: store) }
                BenchCost.report("\(name), seed", [seeded])
                print("BENCH \(name), store: \(try BenchSeed.pages(of: store))")
                let model = world.appState.history
                BenchCost.report(
                    "\(name), reload after a take (200 listed)",
                    BenchCost.samples(10) { model.reload() })
                print("BENCH \(name), rows \(model.rows.count)")

                for query in ["meeting", "quarterdeck", "zzqx"] {
                    BenchCost.report(
                        "\(name), store search \"\(query)\"",
                        try BenchCost.samples(4) {
                            _ = try store.takes(matching: query, limit: 201, before: .distantFuture)
                        })
                }

                world.appState.page = .takes
                var opened = BenchCost.now()
                Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    BenchCost.report("\(name), page open", [opened.elapsed()])
                    for word in ["meeting", "quarterdeck"] {
                        var store: [BenchCost] = []
                        var whole: [BenchCost] = []
                        var line: [String] = []
                        for length in 1...word.count {
                            let start = BenchCost.now()
                            model.query = String(word.prefix(length))
                            store.append(start.elapsed())
                            Self.turn(host)
                            whole.append(start.elapsed())
                            line.append(String(format: "%.0f", whole.last?.ms ?? 0))
                        }
                        BenchCost.report("\(name), key of \"\(word)\", model only", store)
                        BenchCost.report("\(name), key of \"\(word)\", to laid out", whole)
                        print("BENCH \(name), keys of \"\(word)\" ms: \(line)")
                        model.query = ""
                        Self.turn(host)
                    }
                    opened = BenchCost.now()
                    model.show(day: UIWorld.now.addingTimeInterval(-30 * 86400), scroll: true)
                    BenchCost.report(
                        "\(name), show a day 30 days back, model only", [opened.elapsed()])
                    Self.turn(host)
                    BenchCost.report(
                        "\(name), show a day 30 days back, to laid out", [opened.elapsed()])
                    BenchCost.report(
                        "\(name), reload after a take (\(model.rows.count) listed)",
                        BenchCost.samples(5) { model.reload() })
                    let summary = BenchCost.samples(5) {
                        _ = TodaySummary(rows: model.rows, outcomes: model.outcomes)
                    }
                    BenchCost.report(
                        "\(name), today summary of \(model.rows.count) rows", summary)
                }

                try BenchSeed.withCache(kilobytes: 600_000, store) {
                    BenchCost.report(
                        "\(name), candidate: big page cache, store search \"quarterdeck\", first",
                        try BenchCost.samples(1) {
                            _ = try store.takes(
                                matching: "quarterdeck", limit: 201, before: .distantFuture)
                        })
                    BenchCost.report(
                        "\(name), candidate: big page cache, store search \"quarterdeck\", next",
                        try BenchCost.samples(4) {
                            _ = try store.takes(
                                matching: "quarterdeck", limit: 201, before: .distantFuture)
                        })
                }
                do {
                    let before = try BenchSeed.pages(of: store)
                    BenchCost.report(
                        "\(name), candidate: trigram index, build",
                        [try BenchCost.of { try BenchSeed.buildTrigrams(store) }])
                    print("BENCH \(name), store \(before) then \(try BenchSeed.pages(of: store))")
                    for query in ["meeting", "quarterdeck", "zzqx", "mee", "qua"] {
                        var found = 0
                        let cost = try BenchCost.samples(4) {
                            found = try BenchSeed.trigramSearch(query, in: store)
                        }
                        BenchCost.report(
                            "\(name), candidate: trigram index \"\(query)\", \(found) found", cost)
                    }
                } catch {
                    print("BENCH \(name), candidate: trigram index failed: \(error)")
                }
            }
        }

        nonisolated struct Shelf: Sendable, CustomTestStringConvertible {
            let meetings: Int
            let lines: Int
            var testDescription: String { "\(meetings) meetings of \(lines) lines" }
        }

        @Test(arguments: [
            Shelf(meetings: 25, lines: 560), Shelf(meetings: 100, lines: 560),
            Shelf(meetings: 200, lines: 560), Shelf(meetings: 1000, lines: 560),
            Shelf(meetings: 3000, lines: 100),
        ]) func meetingsList(shelf: Shelf) async throws {
            let name = "shelf \(shelf.meetings)x\(shelf.lines)"
            try await UIWorld.run(seeded: false) { world in
                let store = world.store
                try BenchSeed.meetings(shelf.meetings, lines: shelf.lines, into: store)
                print("BENCH \(name), store: \(try BenchSeed.pages(of: store))")
                let model = world.appState.transcripts
                BenchCost.report(
                    "\(name), list reload (launch, page open, each stored line)",
                    BenchCost.samples(6) { model.reload() })
                #expect(model.rows.count == min(shelf.meetings, MeetingsModel.limit))
                BenchCost.report(
                    "\(name), store read of 201",
                    try BenchCost.samples(6) { _ = try store.meetings(limit: 201) })
                for candidate in BenchSeed.ListQuery.allCases {
                    BenchCost.report(
                        "\(name), candidate: \(candidate.rawValue)",
                        try BenchCost.samples(6) { try BenchSeed.list(candidate, in: store) })
                }

                world.appState.page = .meetings
                let opened = BenchCost.now()
                try Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    BenchCost.report("\(name), page open", [opened.elapsed()])
                    guard shelf.meetings == 200 else { return }
                    let live = try BenchSeed.meeting(
                        lines: 2250, start: UIWorld.now.addingTimeInterval(-10800), live: true,
                        into: store)
                    model.reload()
                    Self.turn(host)
                    Self.report(
                        "\(name), a line stored, list on screen",
                        try Self.append(20, to: live, from: 2250, store, model, host))
                    model.open(live)
                    Self.turn(host)
                    Self.report(
                        "\(name), a line stored, 3 h call on screen",
                        try Self.append(20, to: live, from: 2270, store, model, host))
                    model.close()
                    Self.turn(host)
                }
                var pages: [BenchCost] = []
                while model.hasOlder {
                    pages.append(BenchCost.of { model.loadOlder() })
                }
                if !pages.isEmpty {
                    print(
                        "BENCH \(name), \(pages.count) older pages to the end ms: "
                            + "\(pages.map { String(format: "%.0f", $0.ms) }), rows \(model.rows.count)"
                    )
                    BenchCost.report("\(name), older page", pages)
                }
            }
        }

        @Test(arguments: [1, 3, 8]) func oneMeeting(hours: Int) async throws {
            let name = "meeting \(hours) h"
            let lines = hours * 750
            try await UIWorld.run(seeded: false) { world in
                let store = world.store
                let start = UIWorld.now.addingTimeInterval(-Double(hours) * 3600)
                let id = try BenchSeed.meeting(lines: lines, start: start, live: false, into: store)
                let model = world.appState.transcripts
                model.reload()

                BenchCost.report(
                    "\(name), store read",
                    try BenchCost.samples(8) { _ = try store.meeting(id: id) }
                )
                BenchCost.report(
                    "\(name), candidate: store read without heard words",
                    try BenchCost.samples(8) { try BenchSeed.linesWithoutWords(of: id, in: store) })
                let transcript = try #require(try store.meeting(id: id))
                let conversation = MeetingConversation(transcript)
                let longest = conversation.turns.map(\.lines.count).max() ?? 0
                print(
                    "BENCH \(name), \(lines) lines, \(conversation.turns.count) turns, longest \(longest) lines"
                )
                BenchCost.report(
                    "\(name), turns from lines",
                    BenchCost.samples(8) { _ = MeetingConversation(transcript) })
                let starts = conversation.starts
                BenchCost.report(
                    "\(name), turns from lines, keeping starts",
                    BenchCost.samples(8) { _ = MeetingConversation(transcript, keeping: starts) })
                BenchCost.report(
                    "\(name), equal check",
                    BenchCost.samples(8) {
                        _ = MeetingConversation(transcript, keeping: starts) == conversation
                    })
                BenchCost.report(
                    "\(name), line counts", BenchCost.samples(8) { _ = conversation.lineCounts })
                BenchCost.report(
                    "\(name), find \"meeting\"",
                    BenchCost.samples(8) { _ = conversation.found("meeting") })
                BenchCost.report(
                    "\(name), markdown", BenchCost.samples(4) { _ = conversation.markdown() })
                let flat = BenchSeed.monologue(transcript)
                BenchCost.report(
                    "\(name), turns from one voice with no full stops",
                    BenchCost.samples(3) { _ = MeetingConversation(flat) })

                world.appState.page = .meetings
                try Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    var opens: [BenchCost] = []
                    for _ in 0..<5 {
                        model.close()
                        Self.turn(host)
                        opens.append(
                            BenchCost.of {
                                model.open(id)
                                Self.turn(host)
                            })
                    }
                    BenchCost.report("\(name), open, to laid out", opens)

                    let scroll = try #require(Self.scrollView(in: host))
                    let step = scroll.contentView.bounds.height / 2
                    for direction in ["down", "up"] {
                        var steps: [BenchCost] = []
                        var y: CGFloat = direction == "down" ? 0 : Self.height(of: scroll)
                        while direction == "down"
                            ? y < Self.height(of: scroll) && steps.count < 2000 : y > 0
                        {
                            steps.append(
                                BenchCost.of {
                                    scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                                    scroll.reflectScrolledClipView(scroll.contentView)
                                    Self.turn(host)
                                })
                            y += direction == "down" ? step : -step
                        }
                        BenchCost.report(
                            "\(name), scroll \(direction), \(steps.count) half pages", steps)
                    }

                    for word in ["meeting", "quarterdeck"] {
                        var whole: [BenchCost] = []
                        for length in 1...word.count {
                            whole.append(
                                BenchCost.of {
                                    model.query = String(word.prefix(length))
                                    Self.turn(host)
                                })
                        }
                        BenchCost.report("\(name), key of \"\(word)\", to laid out", whole)
                    }
                    let last = try #require(model.found.last?.lines.first?.id)
                    BenchCost.report(
                        "\(name), jump to a found line near the end",
                        [
                            BenchCost.of {
                                model.reveal(last)
                                Self.turn(host)
                                Self.turn(host)
                            }
                        ])
                    let voice = try #require(model.conversation?.people.last?.voice)
                    BenchCost.report(
                        "\(name), rename a voice, to laid out",
                        (0..<4).map { round in
                            BenchCost.of {
                                model.rename(voice, to: "Name \(round)", undo: nil)
                                Self.turn(host)
                            }
                        })
                    model.close()
                    Self.turn(host)

                    let live = try BenchSeed.meeting(
                        lines: lines, start: start.addingTimeInterval(1), live: true, into: store)
                    let opened = BenchCost.of {
                        model.open(live)
                        Self.turn(host)
                    }
                    BenchCost.report("\(name), open while it records", [opened])
                    Self.report(
                        "\(name), a line stored, call on screen",
                        try Self.append(20, to: live, from: lines, store, model, host))
                }
            }
        }

        @Test(arguments: [100, 600, 5000]) func dictionary(entries: Int) async throws {
            let name = "dictionary \(entries)"
            try await UIWorld.run(seeded: false) { world in
                for index in 0..<entries {
                    if index % 3 == 0 {
                        try world.store.addWord("Name\(index)")
                    } else {
                        try world.store.setReplacement(
                            Replacement(spoken: "word \(index)", written: "Word \(index)"),
                            at: UIWorld.now)
                    }
                }
                let model = world.appState.vocabulary
                BenchCost.report("\(name), reload", BenchCost.samples(6) { model.reload() })
                world.appState.page = .dictionary
                let opened = BenchCost.now()
                Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    BenchCost.report("\(name), page open", [opened.elapsed()])
                    var keys: [BenchCost] = []
                    var whole: [BenchCost] = []
                    for query in ["w", "wo", "wor", "word", "word 1", "word 12", ""] {
                        let start = BenchCost.now()
                        model.query = query
                        keys.append(start.elapsed())
                        Self.turn(host)
                        whole.append(start.elapsed())
                    }
                    BenchCost.report("\(name), key, model only", keys)
                    BenchCost.report("\(name), key, to laid out", whole)
                }
            }
        }

        @Test func pagesOpen() async throws {
            try await UIWorld.run { world in
                for page in Page.allCases {
                    world.appState.page = page
                    let opened = BenchCost.now()
                    Offscreen.host(
                        world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                    ) { host in
                        BenchCost.report("open \(page.rawValue), new window", [opened.elapsed()])
                        var switches: [BenchCost] = []
                        for _ in 0..<5 {
                            world.appState.page = page == .privacy ? .today : .privacy
                            Self.turn(host)
                            switches.append(
                                BenchCost.of {
                                    world.appState.page = page
                                    Self.turn(host)
                                })
                        }
                        BenchCost.report("switch to \(page.rawValue)", switches)
                    }
                }
            }
        }

        private static func append(
            _ count: Int, to meeting: UUID, from first: Int, _ store: TakeStore,
            _ model: MeetingsModel, _ host: NSView
        ) throws -> (read: [BenchCost], whole: [BenchCost]) {
            var read: [BenchCost] = []
            var whole: [BenchCost] = []
            for index in first..<(first + count) {
                try BenchSeed.append(index, to: meeting, in: store)
                let start = BenchCost.now()
                model.reload()
                read.append(start.elapsed())
                turn(host)
                whole.append(start.elapsed())
            }
            return (read, whole)
        }

        private static func report(
            _ name: String, _ costs: (read: [BenchCost], whole: [BenchCost])
        ) {
            BenchCost.report("\(name), model only", costs.read)
            BenchCost.report("\(name), to laid out", costs.whole)
        }

        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }

        private static func height(of scroll: NSScrollView) -> CGFloat {
            scroll.documentView?.frame.height ?? 0
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            var found: [NSScrollView] = []
            func walk(_ view: NSView) {
                if let scroll = view as? NSScrollView { found.append(scroll) }
                view.subviews.forEach(walk)
            }
            walk(view)
            return found.max { height(of: $0) < height(of: $1) }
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

    static func takes(_ count: Int, into store: TakeStore) throws {
        let templates = try (0..<40).map { index in
            let words = 8 + index * 11 % 45
            let text = sentence(index + 1, words: words)
            let heard = text.split(separator: " ").enumerated().map {
                HeardWord(
                    text: String($0.element), start: Double($0.offset) / 2,
                    end: Double($0.offset) / 2 + 0.4, confidence: 0.9)
            }
            return try TakeRow(
                TakeRecord(
                    startedAt: now, durationMs: words * 500, rawText: text.lowercased(),
                    finalText: text, mode: .dictate, appBundleID: "com.example.notes",
                    appName: index % 2 == 0 ? "Notes" : "Letters",
                    receipt: index % 9 == 4
                        ? nil
                        : Receipt(appName: "Notes", bundleID: "com.example.notes", text: text),
                    levels: (0..<(words * 6)).map { UInt8($0 * 37 % 200) },
                    microphone: "MacBook Pro Microphone", microphoneTransport: "builtIn",
                    words: heard),
                createdAt: now)
        }
        let rare = Set([count * 4 / 10, count * 7 / 10, count * 95 / 100])
        let newest = now.timeIntervalSinceReferenceDate
        try store.queue.write { db in
            for age in (0..<count).reversed() {
                var row = templates[age % templates.count]
                row.id = UUID().uuidString
                row.startedAt = newest - Double(age) * 1728 - 60
                row.createdAt = row.startedAt
                if rare.contains(age) { row.finalText += " It is on the quarterdeck." }
                try row.insert(db)
            }
        }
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

    static func monologue(_ transcript: MeetingTranscript) -> MeetingTranscript {
        var transcript = transcript
        transcript.lines = transcript.lines.map { line in
            var line = line
            line.track = .call
            line.speakerID = nil
            line.text = line.text.replacing(".", with: "")
            return line
        }
        return transcript
    }

    static func pages(of store: TakeStore) throws -> String {
        try store.queue.read { db in
            let count = try Int.fetchOne(db, sql: "PRAGMA page_count") ?? 0
            let size = try Int.fetchOne(db, sql: "PRAGMA page_size") ?? 0
            let cache = try Int.fetchOne(db, sql: "PRAGMA cache_size") ?? 0
            return "\(count * size / 1_048_576) MB, page cache \(cache)"
        }
    }

    static func withCache(kilobytes: Int, _ store: TakeStore, _ body: () throws -> Void) throws {
        let was = try store.queue.read { try Int.fetchOne($0, sql: "PRAGMA cache_size") } ?? -2000
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = -\(kilobytes)") }
        try body()
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = \(was)") }
    }

    static func buildTrigrams(_ store: TakeStore) throws {
        try store.queue.write { db in
            try db.execute(
                sql: """
                    CREATE VIRTUAL TABLE bench_trigrams USING fts5(
                        finalText, rawText, appName, content='', tokenize='trigram')
                    """)
            try db.execute(
                sql: """
                    INSERT INTO bench_trigrams (rowid, finalText, rawText, appName)
                    SELECT rowid, finalText, rawText, appName FROM takes
                    """)
        }
    }

    static func trigramSearch(_ query: String, in store: TakeStore) throws -> Int {
        try store.queue.read { db in
            try TakeRow.fetchAll(
                db,
                sql: """
                    SELECT * FROM takes WHERE startedAt < ? AND rowid IN (
                        SELECT rowid FROM bench_trigrams WHERE bench_trigrams MATCH ?)
                    ORDER BY startedAt DESC, createdAt DESC LIMIT 201
                    """,
                arguments: [Double.infinity, "\"\(query)\""]
            ).map { try $0.record() }.count
        }
    }

    enum ListQuery: String, CaseIterable {
        case endOnlyWhenOpen = "last end read only while a meeting has no end, count kept"
        case noCount = "last end read only while a meeting has no end, no count"
    }

    static func list(_ query: ListQuery, in store: TakeStore) throws {
        let count =
            query == .noCount
            ? "0" : "(SELECT COUNT(*) FROM meeting_lines WHERE meetingID = meetings.id)"
        _ = try store.queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT meetings.*, \(count) AS lineCount,
                        CASE WHEN endedAt IS NULL THEN
                            (SELECT MAX(endSeconds) FROM meeting_lines WHERE meetingID = meetings.id)
                        END AS lastEnd,
                        (SELECT text FROM meeting_lines WHERE meetingID = meetings.id
                            ORDER BY startSeconds, id LIMIT 1) AS firstLine,
                        (SELECT text FROM meeting_lines WHERE meetingID = meetings.id
                            ORDER BY startSeconds DESC, id DESC LIMIT 1) AS lastLine,
                        (SELECT speakerID FROM meeting_lines WHERE meetingID = meetings.id
                            AND track = 'you' AND speakerID IS NOT NULL
                            ORDER BY startSeconds, id LIMIT 1) AS you
                    FROM meetings ORDER BY startedAt DESC, id DESC LIMIT 201
                    """)
        }
    }

    static func linesWithoutWords(of meeting: UUID, in store: TakeStore) throws {
        _ = try store.queue.read { db in
            try MeetingLineRow.fetchAll(
                db,
                sql: """
                    SELECT id, meetingID, track, speakerID, startSeconds, endSeconds, heard, text,
                        NULL AS words, edited
                    FROM meeting_lines WHERE meetingID = ? ORDER BY startSeconds, id
                    """,
                arguments: [meeting.uuidString]
            ).map { try $0.record() }
        }
    }
}
