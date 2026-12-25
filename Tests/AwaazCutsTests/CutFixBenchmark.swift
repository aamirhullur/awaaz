import AwaazCore
import Foundation
import Synchronization
import Testing

@testable import AwaazCuts
@testable import AwaazWriting

final class Busy: Sendable {
    private let running = Atomic(true)

    init(threads: Int) {
        for _ in 0..<threads {
            let thread = Thread { [self] in
                var value: UInt64 = 1
                while running.load(ordering: .relaxed) {
                    for _ in 0..<10_000 { value = value &* 6_364_136_223_846_793_005 &+ 1 }
                }
                if value == 0 { print("never") }
            }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    func stop() { running.store(false, ordering: .relaxed) }
}

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct CutFixBenchmark {
    static let file = Result {
        try Data(
            contentsOf: URL(
                filePath: ProcessInfo.processInfo.environment["AWAAZ_BENCH_TOKENIZER"] ?? ""))
    }
    static let loadedNow = Result { try CutTokenizer(json: file.get()) }
    static let loadedBefore = Result { try BeforeTokenizer(json: file.get()) }

    static let foreign = [
        "\u{43F}\u{43B}\u{430}\u{43D}", "\u{434}\u{43B}\u{44F}", "\u{3C0}\u{3BB}\u{3AC}\u{3BD}",
        "\u{E9}t\u{E9}", "\u{6771}\u{4EAC}", "\u{D55C}\u{AD6D}", "\u{645}\u{631}\u{62D}",
        "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "\u{1F600}", "na\u{EF}ve", "\u{915}\u{94D}\u{937}",
        "\u{663}\u{664}",
    ]

    static func texts(_ count: Int) -> [(name: String, text: String)] {
        [
            ("everyday", CutEncodingBenchmark.varied(count).joined(separator: " ")),
            (
                "all non-ASCII",
                (0..<count).map { foreign[($0 * 7 + $0 / 12) % 12] + ($0 % 12 == 11 ? "." : "") }
                    .joined(separator: " ")
            ),
        ]
    }

    static func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
    static func wall() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }

    @discardableResult
    static func measure<T>(_ label: String, _ times: Int = 5, _ body: () throws -> T) rethrows -> T
    {
        var last: T?
        var walls: [Double] = []
        var cpus: [Double] = []
        for _ in 0..<times {
            let (w, c) = (wall(), cpu())
            last = try body()
            cpus.append(cpu() - c)
            walls.append(wall() - w)
        }
        report(label, walls, cpus)
        return last!
    }

    static func report(_ label: String, _ walls: [Double], _ cpus: [Double]) {
        func show(_ all: [Double]) -> String {
            let all = all.sorted()
            return String(format: "median %.3f worst %.3f", all[all.count / 2], all[all.count - 1])
        }
        print("BENCH \(label): wall ms \(show(walls)), cpu ms \(show(cpus))")
    }

    private func taggers() throws -> (before: BeforeTagger, after: WordTagger) {
        let runtime = CutRuntime(threshold: 0.9, maxTokens: 512)
        let scorer = FakeScorer { ids in [Float](repeating: 0, count: ids.count) }
        return (
            BeforeTagger(
                tokenizer: try Self.loadedBefore.get(), runtime: runtime, scorer: scorer),
            WordTagger(tokenizer: try Self.loadedNow.get(), runtime: runtime, scorer: scorer)
        )
    }

    @Test(arguments: [false, true])
    func splitting(busy: Bool) throws {
        let load = busy ? Busy(threads: ProcessInfo.processInfo.activeProcessorCount * 2) : nil
        defer { load?.stop() }
        let (before, after) = try taggers()
        for count in [30, 100, 250, 500, 1_000, 2_000] {
            for (name, text) in Self.texts(count) {
                let words = CutWords(text)
                let place = "\(name), \(busy ? "loaded" : "idle"), \(count) words"
                let old = Self.measure("split before, \(place)") {
                    words.segments.flatMap { before.chunks(of: $0, in: words) }
                }
                let new = try Self.measure("split after, \(place)") {
                    try words.segments.flatMap {
                        try after.chunks(of: $0, in: words, by: .now + .seconds(600))
                    }
                }
                #expect(old.map(\.words) == new.map(\.words))
                #expect(old.map(\.tokens) == new.map(\.tokens))
            }
        }
    }

    @Test(arguments: [false, true])
    func theRealBudget(busy: Bool) throws {
        let load = busy ? Busy(threads: ProcessInfo.processInfo.activeProcessorCount * 2) : nil
        defer { load?.stop() }
        let (before, after) = try taggers()
        for count in [30, 250, 400, 500, 1_000, 1_500, 2_000] {
            for (name, text) in Self.texts(count) {
                let words = CutWords(text)
                let place = "\(name), \(busy ? "loaded" : "idle"), \(count) words"
                var stopped = (before: 0, after: 0)
                Self.measure("budget 150 before, \(place)", 5) {
                    if (try? before.cuts(in: words, by: .now + .milliseconds(150))) == nil {
                        stopped.before += 1
                    }
                }
                Self.measure("budget 150 after, \(place)", 5) {
                    if (try? after.cuts(in: words, by: .now + .milliseconds(150))) == nil {
                        stopped.after += 1
                    }
                }
                print(
                    "BENCH dropped of 5, \(place): before \(stopped.before), after \(stopped.after)"
                )
            }
        }
    }

    @Test(arguments: [2, 20])
    func aDeadlineInsideTheSplitting(milliseconds: Int) throws {
        let (before, after) = try taggers()
        let words = CutWords(Self.texts(20_000)[0].text)
        let start = Self.wall()
        #expect(throws: BeforeTagger.Stop.deadline) {
            try before.cuts(in: words, by: .now + .milliseconds(milliseconds))
        }
        let middle = Self.wall()
        #expect(throws: WordTagger.Stop.deadline) {
            try after.cuts(in: words, by: .now + .milliseconds(milliseconds))
        }
        let end = Self.wall()
        print(
            "BENCH deadline \(milliseconds) ms in 20,000 words: gave up after \(middle - start) ms before, \(end - middle) ms after"
        )
    }

    @Test(arguments: [30, 500, 1_000, 2_000, 4_000])
    func theWholeCut(_ count: Int) async throws {
        let text = CutsBenchmark.words(count).joined(separator: " ")
        let heard = ShapedText(heard: text)
        let runtime = CutRuntime(threshold: 0.9, maxTokens: 512)
        let tokenizer = try Self.loadedNow.get()
        let scorer = FakeScorer { ids in ids.indices.map { $0 % 25 == 6 ? 1 : 0 } }
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            WordTagger(tokenizer: tokenizer, runtime: runtime, scorer: scorer)
        }
        await tagger.prepare()
        _ = await tagger.cut(heard, by: .now + .seconds(60))
        var walls: [Double] = []
        var dropped = 0
        for _ in 0..<7 {
            let start = Self.wall()
            let answer = await tagger.cut(heard, by: .now + .milliseconds(150))
            walls.append(Self.wall() - start)
            if answer.fallback != nil { dropped += 1 }
        }
        Self.report(
            "whole cut after, free model, \(count) words, dropped \(dropped) of 7", walls, [0])
        let words = CutWords(text)
        let marked = Set(stride(from: 5, to: count, by: 25))
        Self.measure("part: read words, \(count) words") { CutWords(text) }
        Self.measure("part: reasons for \(marked.count) cuts, \(count) words") {
            CutReason.reasoned(marked, in: words.words[...])
        }
        Self.measure("part: take \(marked.count) out, \(count) words") {
            heard.cutting(words: marked)
        }
        Self.measure("part: compare commands, \(count) words") {
            SpokenCommands.commands(in: text) == SpokenCommands.commands(in: text)
        }
    }

    @Test(arguments: [20, 100, 300, 1_000, 2_000])
    func oneWordWithNoSpaces(_ count: Int) throws {
        let (before, after) = (try Self.loadedBefore.get(), try Self.loadedNow.get())
        let word = String(repeating: "\u{6771}\u{4EAC}", count: count / 2)
        let old = Self.measure("one unspaced word before, \(count) characters", 3) {
            before.encode(word, spaced: true)
        }
        let new = Self.measure("one unspaced word after, \(count) characters", 3) {
            after.encode(word, spaced: true)
        }
        #expect(old == new)
    }

    @Test func randomTextsWithTheFullVocabulary() throws {
        let (before, after) = (try Self.loadedBefore.get(), try Self.loadedNow.get())
        var texts = OddTexts(seed: 2_026, added: after.addedTokens.map(\.content))
        var different = 0
        for _ in 0..<40_000 {
            let text = texts.text()
            for spaced in [true, false]
            where before.encode(text, spaced: spaced) != after.encode(text, spaced: spaced) {
                different += 1
                if different < 10 { print("BENCH differs: \(text.debugDescription)") }
            }
        }
        print("BENCH full vocabulary, 40,000 random texts, 2 encodings each: \(different) differ")
        #expect(different == 0)
    }
}
