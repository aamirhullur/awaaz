import AwaazCore
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore
@testable import AwaazWriting

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct FixTranscriptsBenchmark {
    nonisolated static let clock = ContinuousClock()
    nonisolated static let now = Date(timeIntervalSinceReferenceDate: 780_000_000)
    nonisolated static let common = [
        "the", "plan", "is", "move", "this", "over", "and", "then", "can", "look", "at", "what",
        "it", "does", "when", "people", "ask", "for", "a", "change", "in", "that", "part", "of",
        "work", "before", "next", "week", "to",
    ]

    nonisolated static func ms(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15
    }

    nonisolated static func text(_ index: Int) -> String {
        var state = UInt64(index + 1)
        var words = (0..<40).map { _ -> String in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return common[Int((state >> 33) % UInt64(common.count))]
        }
        if index % 3 == 0 { words += ["we", "read"] }
        if index % 5_000 == 7 { words.append("keldrin") }
        return words.joined(separator: " ")
    }

    nonisolated static func fix(_ heard: String, _ after: String) -> ObservedFix {
        ObservedFix(
            before: heard, after: after, shaped: ShapedText(heard: heard), takeID: UUID(),
            locale: Locale(identifier: "en_US"), at: now)
    }

    nonisolated static func report(_ name: String, _ size: Int, _ times: [Double]) {
        let times = times.sorted()
        print(
            "BENCH \(name) | n=\(size) | "
                + String(
                    format: "median %.2f ms worst %.2f ms", times[times.count / 2], times.last ?? 0)
                + " | \(times.count) runs")
    }

    nonisolated static func measure(
        _ name: String, _ size: Int, _ body: () throws -> Void
    ) rethrows {
        try body()
        var wall: [Double] = []
        var cpu: [Double] = []
        while wall.count < 5 || (wall.count < 40 && wall.reduce(0, +) < 400) {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            wall.append(ms(try clock.measure { try body() }))
            cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6)
        }
        report(name + ", wall", size, wall)
        report(name + ", cpu", size, cpu)
    }

    @Test func fixes() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let learner = FixLearner(spellChecker: KnowingSpellChecker())
        let read = (0..<3).map { _ in
            PendingFix(
                heard: "to read", written: "to reed", takeID: UUID(),
                at: Self.now.addingTimeInterval(-86_400))
        }
        let long = " and then we can look at what it does before the next week starts over there"
        let cases: [(String, ObservedFix, FixKnowledge)] = [
            (
                "rare word", Self.fix("please ask keldrin" + long, "please ask Keldrun" + long),
                FixKnowledge()
            ),
            (
                "phrase in a third of takes",
                Self.fix("today we read it" + long, "today we reed it" + long), FixKnowledge()
            ),
            (
                "rare phrase, its word in a third of takes",
                Self.fix("I want to read it" + long, "I want to reed it" + long),
                FixKnowledge(pending: read)
            ),
            (
                "accented word",
                Self.fix("please ask caf\u{E9}nor" + long, "please ask Caf\u{E9}nur" + long),
                FixKnowledge()
            ),
            (
                "three accented words",
                Self.fix(
                    "ask caf\u{E9}nor then caf\u{E9}dor then caf\u{E9}lor" + long,
                    "ask Caf\u{E9}nur then Caf\u{E9}dur then Caf\u{E9}lur" + long), FixKnowledge()
            ),
            (
                "turned down for its words",
                Self.fix("please ask keldrin" + long, "please ask Keldrun" + long),
                FixKnowledge(typed: [Replacement(spoken: "keldrin", written: "Kel")])
            ),
        ]
        var saved = 0
        for size in [5_000, 20_000, 40_000] {
            for index in saved..<size {
                let text = Self.text(index)
                try store.save(
                    TakeRecord(
                        startedAt: Self.now.addingTimeInterval(-Double(index) * 864),
                        durationMs: 15_000, rawText: text, finalText: text, mode: .dictate,
                        appBundleID: "com.example.editor", appName: "Editor",
                        levels: Array(repeating: 9, count: 180)),
                    audioData: nil)
            }
            saved = size
            for (name, fix, knowledge) in cases {
                let before = {
                    let every = try store.heardTranscripts(holding: [])
                    return learner.decide(fix, knowing: knowledge) { _ in every }
                }
                let after = {
                    try learner.decide(fix, knowing: knowledge) {
                        try store.heardTranscripts(holding: $0)
                    }
                }
                let decided = try before()
                #expect(try after() == decided)
                print("BENCH decided \(name) | n=\(size) | \(decided.map(\.decision))")
                try Self.measure("before, \(name)", size) { _ = try before() }
                try Self.measure("after, \(name)", size) { _ = try after() }
            }
            try Self.measure("store held before", size) {
                _ = try store.heardTranscripts(holding: [])
            }
            try Self.measure("store held after, rare word", size) {
                _ = try store.heardTranscripts(holding: Shaper.pieces(heardBy: "keldrin"))
            }
        }
        let (_, fix, knowledge) = cases[0]
        let paths: [(String, @Sendable () throws -> Void)] = [
            (
                "before",
                {
                    let every = try store.heardTranscripts(holding: [])
                    _ = learner.decide(fix, knowing: knowledge) { _ in every }
                }
            ),
            (
                "after",
                {
                    _ = try learner.decide(fix, knowing: knowledge) {
                        try store.heardTranscripts(holding: $0)
                    }
                }
            ),
        ]
        for (name, path) in paths {
            let weighing = Flag()
            let weighed = DispatchGroup()
            DispatchQueue.global(qos: .userInitiated).async(group: weighed) {
                while weighing.isOn { try? path() }
            }
            var saves: [Double] = []
            for index in 0..<60 {
                Thread.sleep(forTimeInterval: 0.037)
                let take = TakeRecord(
                    startedAt: Self.now.addingTimeInterval(Double(index)), durationMs: 2_000,
                    rawText: "one more", finalText: "One more.", mode: .dictate,
                    appBundleID: nil, appName: nil)
                saves.append(
                    Self.ms(try Self.clock.measure { try store.save(take, audioData: nil) }))
                try store.delete(id: take.id)
            }
            weighing.turnOff()
            weighed.wait()
            Self.report("save while weighing, \(name)", saved, saves)

            let busy = Flag()
            let burning = DispatchGroup()
            for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * 2) {
                let thread = Thread {
                    var value = 1.0
                    while busy.isOn {
                        for _ in 0..<10_000 { value = (value * 1.0000001).squareRoot() }
                    }
                    withExtendedLifetime(value) {}
                    burning.leave()
                }
                thread.qualityOfService = .userInitiated
                burning.enter()
                thread.start()
            }
            try Self.measure("loaded machine, \(name), rare word", saved) { try path() }
            busy.turnOff()
            burning.wait()
        }
    }
}

nonisolated final class Flag: Sendable {
    private let state = Mutex(true)
    var isOn: Bool { state.withLock { $0 } }
    func turnOff() { state.withLock { $0 = false } }
}
