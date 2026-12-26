import AwaazCore
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazStore
@testable import AwaazWriting

// ADR 0009 D203
@Suite struct FixTranscriptsTests {
    private static let now = Date(timeIntervalSinceReferenceDate: 780_000_000)

    private static let spoken = [
        "keldrin", "Kubectl", "kk", "k", "back it up", "etme", "etme's portal", "post grass",
        "don't", "claud coad", "caf\u{E9}", "the caf\u{E9}", "cafe\u{301} noor", "na\u{EF}ve",
        "\u{130}zmir", "stra\u{DF}e", "\u{FB01}le", "R.V.A.", "c++", "node.js", "gpt-4",
        "foo_bar", "100%", "a\\b", "8 now", "the", "to read", "read", "...", "squash march",
    ]

    private static func variants(of words: String) -> [String] {
        let spaces = ["  ", "\n", "\r\n", "\t", "\u{A0}", "\u{2003}", ", ", "-", "\0", ""]
        let letters = [
            ("k", "\u{212A}"), ("s", "\u{17F}"), ("i", "\u{131}"), ("e", "_"), ("a", "%"),
            ("'", "\u{2019}"), ("e", "e\u{301}"), ("fi", "\u{FB01}"), ("t", "t\u{200D}"),
        ]
        return [
            words, words.uppercased(), words.capitalized, words.lowercased(),
            words.decomposedStringWithCanonicalMapping,
            words.precomposedStringWithCanonicalMapping,
            words.uppercased().decomposedStringWithCanonicalMapping,
            words.folding(options: .diacriticInsensitive, locale: nil),
            words.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? words,
            words + "'s", words.uppercased() + "'S", words + "s", "un" + words, words + "\0",
            "note\0 " + words,
            "\(words) \(words)", words.split(separator: " ").reversed().joined(separator: " "),
        ] + spaces.map { words.replacing(" ", with: $0) }
            + letters.map { words.lowercased().replacing($0.0, with: $0.1) }
    }

    private static func save(_ texts: [String], daysAgo: Double, in store: TakeStore) throws {
        for (index, text) in texts.enumerated() {
            try store.save(
                TakeRecord(
                    startedAt: now.addingTimeInterval(-daysAgo * 86_400 - Double(index)),
                    durationMs: 2000, rawText: text, finalText: text, mode: .dictate,
                    appBundleID: nil, appName: nil),
                audioData: nil)
        }
    }

    private func withStore(_ body: (TakeStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-fix-transcripts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(try TakeStore(directory: directory, custody: InMemoryKeyCustody()))
    }

    @Test func noTranscriptARuleChangesIsLeftOut() throws {
        try withStore { store in
            for words in Self.spoken {
                try Self.save(
                    Self.variants(of: words).enumerated().map { index, text in
                        index.isMultiple(of: 3) ? text : "so \(text), then we move on"
                    }, daysAgo: 3, in: store)
            }
            let every = try store.heardTranscripts(holding: [])
            var narrowed = 0
            for heard in Self.spoken.map(Replacement.key) {
                let rule = Shaper(
                    replacements: [Replacement(spoken: heard, written: "Zzyzx")], snippets: [])
                let read = try store.heardTranscripts(holding: Shaper.pieces(heardBy: heard))
                let changes = { (transcripts: [HeardTranscript]) in
                    Set(transcripts.filter { rule.expand($0.text) != $0.text })
                }
                #expect(changes(read) == changes(every), "\(heard)")
                if read.count < every.count { narrowed += 1 }
            }
            #expect(narrowed > Self.spoken.count / 2)
        }
    }

    private static let fixes = [
        ("keldrin", "Keldrun", 0, 0), ("etme", "Aetme", 4, 1), ("post grass", "Postgres", 8, 3),
        ("claud coad", "Claude Code", 16, 0), ("squash march", "squash merge", 2, 0),
        ("to read", "to reed", 16, 0), ("caf\u{E9}noor", "Caf\u{E9}nour", 3, 0),
        ("my evan", "my ayvon", 1, 0), ("back", "bake", 12, 2),
    ]

    @Test func everyDecisionIsTheOneAllTranscriptsGive() throws {
        try withStore { store in
            for (heard, _, recentTakes, oldTakes) in Self.fixes {
                let texts = Self.variants(of: heard).map { "so \($0) then" }
                try Self.save(Array(texts.prefix(recentTakes)), daysAgo: 2, in: store)
                try Self.save(Array(texts.prefix(oldTakes)), daysAgo: 50, in: store)
            }
            let every = try store.heardTranscripts(holding: [])
            let learner = FixLearner(spellChecker: KnowingSpellChecker())
            var seen: Set<String> = []
            for first in Self.fixes {
                for second in Self.fixes {
                    for earlier in [0, 1, 2, 8] {
                        let said = { (one: String, two: String) in
                            "please look at what \(one) does before we all "
                                + "go over there and ask them about \(two) again next week"
                        }
                        let shaped = ShapedText(heard: said(first.0, second.0))
                        let fix = ObservedFix(
                            before: shaped.text, after: said(first.1, second.1), shaped: shaped,
                            takeID: UUID(), locale: Locale(identifier: "en_US"), at: Self.now)
                        let alone = learner.decide(fix, knowing: FixKnowledge()) { _ in [] }
                        let pending = alone.flatMap { candidate -> [PendingFix] in
                            switch candidate.decision {
                            case .learn(let heard, let written, _),
                                .pending(let heard, let written, _):
                                (0..<earlier).map { _ in
                                    PendingFix(
                                        heard: heard, written: written, takeID: UUID(),
                                        at: Self.now.addingTimeInterval(-86_400))
                                }
                            case .misfire, .reject: []
                            }
                        }
                        let knowledge = FixKnowledge(pending: pending)
                        let before = learner.decide(fix, knowing: knowledge) { _ in every }
                        let after = try learner.decide(fix, knowing: knowledge) {
                            try store.heardTranscripts(holding: $0)
                        }
                        #expect(after == before, "\(first.0), \(second.0), \(earlier)")
                        #expect(before.count == 2)
                        for candidate in before {
                            switch candidate.decision {
                            case .learn: seen.insert("learned")
                            case .reject(.blastRadius): seen.insert("too many takes")
                            case .pending(_, _, .fixRatio): seen.insert("too few fixed")
                            case .pending: seen.insert("kept for later")
                            case .misfire, .reject: break
                            }
                        }
                    }
                }
            }
            #expect(seen == ["learned", "too many takes", "too few fixed", "kept for later"])
        }
    }

    @Test func aFixTurnedDownForItsWordsReadsNoTranscript() {
        let shaped = ShapedText(heard: "log into etme and check the claim")
        let fix = ObservedFix(
            before: shaped.text, after: "log into Aetme and check the claim", shaped: shaped,
            takeID: UUID(), locale: Locale(identifier: "en_US"), at: Self.now)
        let learner = FixLearner(spellChecker: KnowingSpellChecker())
        var asked: [[String]] = []
        let read = { (pieces: [String]) -> [HeardTranscript] in
            asked.append(pieces)
            return []
        }
        let rule = Replacement(spoken: "etme", written: "Etme Inc")
        _ = learner.decide(fix, knowing: FixKnowledge(typed: [rule]), transcripts: read)
        #expect(asked.isEmpty)
        _ = learner.decide(fix, knowing: FixKnowledge(), transcripts: read)
        #expect(asked == [["etme"]])
    }
}
