import AwaazCore
import AwaazMeetings
import AwaazStore
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazSpeakers

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct LongMeetingLinesBenchmark {
    static let words = [
        "we", "should", "ship", "the", "panel", "before", "friday", "because", "it", "is", "late",
        "and", "nobody", "can", "read", "that", "page", "yet", "so", "please", "check", "numbers",
    ]
    static let firsts = [
        "Tamsin", "Odile", "Bram", "Wren", "Ivo", "Juno", "Kasper", "Liesel", "Milo", "Nerys",
        "Orla", "Piers", "Quill", "Rosalba", "Soren", "Thora", "Ulric", "Vesna", "Wystan", "Yorick",
    ]
    static let clock = ContinuousClock()
    static let sizes: [(hours: Double, people: Int)] = [
        (1, 2), (1, 6), (1, 20), (3, 2), (3, 6), (3, 20), (8, 2), (8, 6), (8, 20),
    ]

    struct Call {
        var lines: [HeardLine] = []
        var records: [MeetingLineRecord] = []
        var voices: [Int?] = []
        var signals = MeetSignals()
        let began = Date(timeIntervalSince1970: 1_800_000_000)
        let names: [String]

        init(hours: Double, people: Int) {
            names = firsts.prefix(people).map { "\($0) Halloway" }
            var seed: UInt64 = 11
            func roll(_ bound: Int) -> Int {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Int(seed >> 33) % bound
            }
            for index in 0..<Int(hours * 800) {
                let start = Double(index) * 4.5
                let isYou = roll(5) == 0
                let voice = isYou ? nil : roll(people)
                var text = (0..<12).map { _ in words[roll(words.count)] }
                if roll(12) == 0 { text.insert(firsts[roll(people)] + ",", at: 0) }
                let spoken = text.joined(separator: " ") + (roll(6) == 0 ? "?" : ".")
                lines.append(
                    HeardLine(
                        track: isYou ? .you : .call, start: start, end: start + 4, words: [],
                        text: spoken, level: 0.3, phrase: index))
                records.append(
                    MeetingLineRecord(
                        id: Int64(index + 1), track: isYou ? .you : .call, start: start,
                        end: start + 4, heard: spoken, text: spoken,
                        words: text.enumerated().map {
                            MeetingWord(
                                text: $1, start: start + Double($0) / 3,
                                end: start + Double($0) / 3 + 0.3)
                        }))
                voices.append(voice)
                guard let voice else { continue }
                for (from, to) in [(0.2, 1.9), (2.3, 4.2)] {
                    signals.speaking(names[voice], at: began.addingTimeInterval(start + from))
                    signals.stopped(names[voice], at: began.addingTimeInterval(start + to))
                }
            }
        }

        var end: Double { Double(lines.count) * 4.5 }

        func window(_ index: Int) -> WindowAnalysis {
            let offset = Double(index) * 2
            var slots: [Int] = []
            var weights = [[Float]](repeating: [0, 0, 0], count: 589)
            let near = Int(offset / 4.5)
            for line in max(0, near - 1)..<min(lines.count, near + 4) {
                guard let voice = voices[line] else { continue }
                let from = max(0, Int((lines[line].start - offset) * 58.9))
                let to = min(589, Int((lines[line].end - offset) * 58.9))
                guard from < to, slots.contains(voice) || slots.count < 3 else { continue }
                if !slots.contains(voice) { slots.append(voice) }
                let slot = slots.firstIndex(of: voice) ?? 0
                for frame in from..<to { weights[frame][slot] = 1 }
            }
            return WindowAnalysis(
                SegmentationOutput(
                    logProbs: [], speakerWeights: [weights], numChunks: 1, numFrames: 589,
                    numSpeakers: 3, chunkOffsets: [offset], frameDuration: 10.0 / 589),
                slots.enumerated().map { slot, voice in
                    TimedEmbedding(
                        chunkIndex: 0, speakerIndex: slot, startFrame: 0, endFrame: 589,
                        frameWeights: [], startTime: offset, endTime: offset + 10,
                        embedding256: LongMeetingLinesBenchmark.embedding(voice), rho128: [])
                })
        }
    }

    static func embedding(_ voice: Int) -> [Float] {
        (0..<256).map { $0 % 24 == voice ? 1 : 0.01 }
    }

    @Test func whileTheCallGoesOn() throws {
        for (hours, people) in Self.sizes {
            let call = Call(hours: hours, people: people)
            let prints = (0..<50).map { person in
                Voiceprint(
                    name: "Person \(person)",
                    embedding: (0..<256).map { Float((($0 + person) * 7919) % 101) / 101 },
                    speech: 60)
            }
            var excerpt = MeetingExcerpt()
            var live = LiveVoices()
            var window = 0
            func hear(through end: Double) {
                while Double(window) * 2 + 10 <= end {
                    live.take(call.window(window))
                    window += 1
                }
            }
            let early = call.lines.count - 40
            for start in stride(from: 0, to: early, by: 40) {
                let batch = start..<min(start + 40, early)
                for index in batch {
                    excerpt.add([call.lines[index]], stored: [Int64(index + 1)])
                }
                hear(through: call.lines[batch.upperBound - 1].end + 12)
                _ = excerpt.label(by: live, voiceprints: prints)
            }
            var shown = excerpt.shown
            var ids: [ShownSpeakers.Speaker: UUID] = [:]
            var costs: [String: [Duration]] = [:]
            func time<T>(_ step: String, _ work: () -> T) -> T {
                let began = Self.clock.now
                let value = work()
                costs[step, default: []].append(Self.clock.now - began)
                return value
            }
            func observed() {
                time("shown speakers read and compared, each change") {
                    let next = excerpt.shown
                    guard next != shown else { return }
                    _ = next.kept(&ids, reading: 1)
                    shown = next
                }
            }
            let now = call.began.addingTimeInterval(call.end)
            for index in early..<call.lines.count {
                time("add one line") {
                    excerpt.add([call.lines[index]], stored: [Int64(index + 1)])
                }
                observed()
                let marks = time("Meet marks built, each line and each Meet signal") {
                    MeetMarks(call.signals, since: call.began, now: now)
                }
                let named = time("rows named by Meet, each line and each Meet signal") {
                    excerpt.name(by: marks)
                }
                if named { observed() }
                hear(through: call.lines[index].end)
                let labelled = time("rows labelled by voice, each line and each window") {
                    excerpt.label(by: live, voiceprints: prints)
                }
                if labelled { observed() }
            }
            report(
                "\(hours) h, \(people) voices, live, \(call.lines.count) lines, "
                    + "\(call.signals.turns.count) Meet turns", costs)
        }
    }

    @Test func onceTheVoicesAreSorted() throws {
        for (hours, people) in Self.sizes {
            let call = Call(hours: hours, people: people)
            let directory = FileManager.default.temporaryDirectory.appending(
                path: "awaaz-bench-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var spans: [SpeakerSpan] = []
            for (line, voice) in zip(call.lines, call.voices) {
                guard let voice else { continue }
                spans.append(
                    SpeakerSpan(start: line.start, end: line.start + 1.8, speaker: voice))
                spans.append(SpeakerSpan(start: line.start + 2, end: line.end, speaker: voice))
            }
            let sorting = SpeakerSorting(
                spans: spans, speech: Array(repeating: 600, count: people),
                centroids: (0..<people).map(Self.embedding))
            let invites = InviteList(people: call.names.map { InviteList.Person(name: $0) })
            let dictionary = (0..<200).map {
                Replacement(spoken: "sounds \($0)", written: "Written\($0)")
            }
            var costs: [String: [Duration]] = [:]
            func time<T>(_ step: String, _ work: () throws -> T) rethrows -> T {
                let began = Self.clock.now
                let value = try work()
                costs[step, default: []].append(Self.clock.now - began)
                return value
            }
            let meeting = MeetingRecord(
                startedAt: call.began, title: "Standup", appBundleID: "com.example.call",
                appName: "Call", state: .recording, locale: "en-US")
            try store.restore(
                StoredMeeting(
                    meeting: meeting, speakers: [], lines: call.records, names: [], marks: []))
            let records = (1...people).map { MeetingSpeakerRecord(label: $0) }
            var assigned: [Int64: UUID] = [:]
            for (index, voice) in call.voices.enumerated() {
                if let voice { assigned[Int64(index + 1)] = records[voice].id }
            }
            try time("live: store every line's speaker the first time") {
                try store.keepLiveSpeakers(
                    of: meeting.id, reading: 1, speakers: records, lines: assigned)
            }
            for reading in 2...21 {
                assigned[Int64(call.lines.count - reading)] = records[reading % people].id
                try time("live: store the speakers after one line") {
                    try store.keepLiveSpeakers(
                        of: meeting.id, reading: reading, speakers: records, lines: assigned)
                }
            }
            for _ in 0..<5 {
                try store.endMeeting(
                    id: meeting.id, at: call.began.addingTimeInterval(call.end), state: .sorting)
                let lines = try time("end: read the lines") {
                    try #require(try store.meeting(id: meeting.id)).lines
                }
                let marks = time("end: build Meet marks") {
                    MeetMarks(call.signals, since: call.began, now: call.began)
                }
                let assignment = time("end: voices to lines, no Meet") {
                    SpeakerAssignment(lines, by: sorting)
                }
                _ = time("end: voices to lines, with Meet") {
                    SpeakerAssignment(lines, by: sorting, marks: marks)
                }
                let offered = time("end: names from the talk") {
                    assignment.suggestedNames(in: lines, invites: invites, dictionary: dictionary)
                }
                try time("end: store speakers and ready") {
                    try store.completeSpeakerSorting(
                        of: meeting.id, speakers: assignment.speakers(asking: offered),
                        lines: assignment.lines)
                }
            }
            report("\(hours) h, \(people) voices, \(call.lines.count) lines", costs)
        }
    }

    private func report(_ name: String, _ costs: [String: [Duration]]) {
        for (step, spent) in costs.sorted(by: { $0.key < $1.key }) {
            let sorted = spent.sorted()
            let middle = sorted[sorted.count / 2] / .milliseconds(1)
            let worst = (sorted.last ?? .zero) / .milliseconds(1)
            print(
                "BENCH \(name): \(step): "
                    + String(format: "median %.3f ms worst %.3f ms", middle, worst)
                    + " of \(spent.count)")
        }
        fflush(stdout)
    }
}
