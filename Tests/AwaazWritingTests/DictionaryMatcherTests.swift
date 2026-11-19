import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

@Suite struct DictionaryMatcherTests {
    /// Words from real takes the live engine got wrong, plus a few that look like common words.
    private let matcher = DictionaryMatcher(words: [
        "T3 Code", "Aedne", "cmux", "Claude", "ChatGPT", "CLAUDE.md", "Tailscale", "worktree",
        "Hertz", "Xcode", "Unified", "Costco", "Gabcorp", "Codex", "Parakeet", "Claude Code",
        "Raycast", "Cursor", "Chrome", "Qwen",
    ])

    @Test(
        "runs spelled like a dictionary word, or a near miss that sounds the same, become it",
        arguments: [
            ("So T3 code has its own MCP", "So T3 Code has its own MCP"),
            ("log into Edne and check", "log into Aedne and check"),
            ("open it in see mux", "open it in cmux"),
            ("open it in c mux", "open it in cmux"),
            ("See mux is open", "Cmux is open"),
            ("ask Chat GPT", "ask ChatGPT"),
            ("ask chat-gpt", "ask ChatGPT"),
            ("check tail scale", "check Tailscale"),
            ("make a work tree", "make a worktree"),
            ("Work tree first", "Worktree first"),
            ("was using raycast today", "was using Raycast today"),
            ("was using raycst", "was using Raycast"),
            ("do the D3 code MCP", "do the T3 Code MCP"),
            ("a gab corp test", "a Gabcorp test"),
            ("a para keet model", "a Parakeet model"),
            ("Open the Claude MD file in T3 code", "Open the CLAUDE.md file in T3 Code"),
            ("then claude code, then claude", "then Claude Code, then claude"),
            ("log into Edne's portal", "log into Aedne's portal"),
        ])
    func corrects(text: String, expected: String) {
        #expect(matcher.correct(text) == expected)
    }

    /// Parakeet wrote Fivetran as "5tran", "5 tran" and "5TRAN" in one day (2026-11-16), after a
    /// fix had added fivetran to the dictionary, and only "five tran" came out right.
    @Test(
        "a digit is read as the word it says, so a run spelled with one becomes the word",
        arguments: [
            ("we moved off of 5tran and", "we moved off of fivetran and"),
            ("This is what our 5tran looks like", "This is what our fivetran looks like"),
            ("data we get from 5 tran", "data we get from fivetran"),
            ("5tran is slow", "Fivetran is slow"),
            ("research into 5TRAN limits", "research into fivetran limits"),
            ("it pasted five tran", "it pasted fivetran"),
        ])
    func readsDigitsAsWords(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["fivetran"]).correct(text) == expected)
    }

    @Test(
        "a run with a digit that does not say the dictionary word stays",
        arguments: ["we moved off of 6tran", "it is 5 now", "a 5 run", "5", "5tran5"])
    func leavesOtherDigitsAlone(text: String) {
        #expect(DictionaryMatcher(words: ["fivetran", "Aedne"]).correct(text) == text)
    }

    @Test(
        "what is not clearly a dictionary word is left exactly as it is",
        arguments: [
            // Numbers are never a dictionary word, however close they sound.
            "It is 8 now", "Okay, I opened the 8 now.", "Eight now", "I opened the 8NA tab.",
            // Common words are never pulled to a similar dictionary word.
            "Is it in the cloud?", "I had a cold code review", "the codecs and the code",
            "Here comes the heroes", "my labor costs", "a gap corp test", "it's a parade",
            // A single common word is never recased, even when it is a dictionary word.
            "the unified plan", "go to costco", "Unified is the engine", "the listening cursor",
            // Frequent names are in the common words too, so they are left as written, and a
            // dictionary word that is a common word has no near misses.
            "ping hertz", "ask Claud", "chroma near zero",
            // A near miss never adds or drops a digit.
            "Qwen3 4B is the slowest",
            // Possessives and longer words around a dictionary word stay.
            "claude's reply", "Aednes and Hertzes",
            // Words split by punctuation are not one run.
            "see, mux", "T3. Code", "see\nmux",
            // A sounded-out letter that leaves only common words is ordinary English.
            "open it in ex code",
            // Already right, or inside a longer word such as a file name or an address.
            "CLAUDE.md and claude.md", "hertz.local", "see/mux",
            "T3 Code, Aedne, cmux and CLAUDE.md", "",
        ])
    func leavesAlone(text: String) {
        #expect(matcher.correct(text) == text)
    }

    /// The Dictionary page keeps words as replacements: what they write is matched too, here
    /// from a real dictionary on 2026-10-04.
    @Test(
        "a replacement's written side is a dictionary word",
        arguments: [
            ("check aivan first", "check ayvon first"),
            ("make a work tree", "make a worktree"),
            ("ask opus 5-5", "ask opus-5-5"),
            ("It is 8 now", "It is 8 now"),
        ])
    func replacementsWriteDictionaryWords(text: String, expected: String) {
        let replacements = [
            Replacement(spoken: "Evon", written: "ayvon"),
            Replacement(spoken: "aton", written: "ayvon"),
            Replacement(spoken: "work tree", written: "worktree"),
            Replacement(spoken: "Opus55", written: "opus-5-5"),
        ]
        let matcher = DictionaryMatcher(words: [], replacements: replacements)
        #expect(matcher.correct(text) == expected)
    }

    /// Parakeet's spellings of "awaaz" in real takes, 2026-10-04: a "v" for the "w".
    @Test(
        "an accent's merged sounds reach a single uncommon dictionary word",
        arguments: [
            ("What's the status of Avas?", "What's the status of awaaz?"),
            ("another trial of Avaz", "another trial of awaaz"),
            ("the word avas", "the word awaaz"),
            ("the word Abbas", "the word Abbas"),
            ("it was a vase", "it was a vase"),
            ("Avas is ready. Avas works", "Awaaz is ready. Awaaz works"),
            ("an email from Aidne", "an email from Aidne"),
        ])
    func accentMisses(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["awaaz", "ayvon"]).correct(text) == expected)
    }

    /// Parakeet's spellings of "claude.md" in real takes, 2026-11-18: the name misheard, the
    /// ".md" kept.
    @Test(
        "a file name misheard in one part becomes the dictionary's file name",
        arguments: [
            ("update the cloud.md file", "update the claude.md file"),
            ("open clot.md", "open claude.md"),
            ("and clod.md too", "and claude.md too"),
            ("Cloud.md first", "Claude.md first"),
            ("is cloud.md's rule", "is claude.md's rule"),
            // Other file names, separators and endings stay.
            ("building.md", "building.md"), ("agents.md", "agents.md"),
            ("longjobs.md", "longjobs.md"), ("cloud/md", "cloud/md"), ("cloud.mdx", "cloud.mdx"),
            ("cloud.com", "cloud.com"), ("crowd.md", "crowd.md"),
            // Spelled as the dictionary has it, in another case, it is what was meant.
            ("see Claude.md", "see Claude.md"),
            // Only a dictionary word written with the same punctuation is reached.
            ("see/mux", "see/mux"), ("see.mux", "see.mux"),
        ])
    func gluedNames(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["claude.md", "cmux"]).correct(text) == expected)
    }

    @Test(
        "a file name needs one part spelled the same, and the rest to sound the same from the same letter, with as many beats",
        arguments: [
            "cloud.nodes",  // no part spelled the same
            "kloud.md",  // another first letter
            "collude.md",  // another number of beats
            "www.cloud.md",  // more parts
        ])
    func gluedNeedsEvidence(text: String) {
        #expect(DictionaryMatcher(words: ["claude.md", "claude.notes"]).correct(text) == text)
    }

    @Test("two glued dictionary words that sound alike never swap")
    func gluedDictionaryWordsStay() {
        let matcher = DictionaryMatcher(words: ["claude.md", "cloud.md"])
        #expect(matcher.correct("cloud.md and claude.md") == "cloud.md and claude.md")
    }

    @Test("a misheard file name takes the dictionary's case")
    func gluedNameCase() {
        #expect(matcher.correct("edit cloud.md now") == "edit CLAUDE.md now")
        #expect(matcher.correct("Cloud.md first") == "CLAUDE.md first")
    }

    @Test(
        "a word that starts a line starts a sentence",
        arguments: [
            ("ok\nAvas is good", "ok\nAwaaz is good"),
            ("ok\n  Avas is good", "ok\n  Awaaz is good"),
            ("ok.\nAvas is good", "ok.\nAwaaz is good"),
            ("ok Avas is good", "ok awaaz is good"),
        ])
    func aLineBreakStartsASentence(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["awaaz"]).correct(text) == expected)
    }

    @Test("punctuation, spacing and the neighbouring words are kept byte for byte")
    func keepsEverythingElse() {
        #expect(
            matcher.correct("  Open the Claude MD file in T3   code!\n(Edne?)  ")
                == "  Open the CLAUDE.md file in T3 Code!\n(Aedne?)  ")
        #expect(
            matcher.correct("\"see mux\" -- then, Edne; done.") == "\"cmux\" -- then, Aedne; done.")
    }

    @Test("a near miss next to a common word replaces only the near miss")
    func nearMissKeepsNeighbours() {
        #expect(matcher.correct("the Edne plan") == "the Aedne plan")
        #expect(matcher.correct("a Edne") == "a Aedne")
        #expect(matcher.correct("into Edne") == "into Aedne")
    }

    @Test("an all-lowercase dictionary word follows the run's capitals")
    func lowercaseFollowsCapitals() {
        #expect(matcher.correct("SEE MUX now") == "CMUX now")
        #expect(matcher.correct("Tail scale") == "Tailscale")
    }

    @Test("a common dictionary word is never made by joining common words")
    func commonTermsNeverJoin() {
        let matcher = DictionaryMatcher(words: ["Everyday", "Upwork"])
        #expect(matcher.correct("I run every day") == "I run every day")
        #expect(matcher.correct("post it on up work") == "post it on Upwork")
    }

    @Test("an empty dictionary changes nothing")
    func emptyDictionary() {
        #expect(DictionaryMatcher(words: []).correct("see mux in T3 code") == "see mux in T3 code")
        #expect(DictionaryMatcher(words: ["", " - "]).correct("see mux") == "see mux")
    }

    @Test("the matcher runs on English takes only")
    func englishOnly() {
        #expect(DictionaryMatcher.applies(to: Locale(identifier: "en_US")))
        #expect(DictionaryMatcher.applies(to: Locale(identifier: "en-GB")))
        #expect(!DictionaryMatcher.applies(to: Locale(identifier: "hi_IN")))
        #expect(!DictionaryMatcher.applies(to: Locale(identifier: "fr_FR")))
    }

    @Test(
        "words that sound alike share a key",
        arguments: [
            ("Edne", "Aedne"), ("Claud", "Claude"), ("seemux", "SEE MUX"), ("phone", "fone"),
            ("knight", "night"), ("science", "sience"),
        ])
    func phoneticKeysMatch(lhs: String, rhs: String) {
        #expect(PhoneticKey.of(lhs) == PhoneticKey.of(rhs))
    }

    @Test(
        "words that sound different do not",
        arguments: [
            ("Hertz", "heroes"), ("Parakeet", "parade"), ("cmux", "seemux"), ("bat", "pat"),
        ])
    func phoneticKeysDiffer(lhs: String, rhs: String) {
        #expect(PhoneticKey.of(lhs) != PhoneticKey.of(rhs))
    }

    /// `AWAAZ_DICTIONARY_CHECK=<folder> AWAAZ_DICTIONARY_WORDS=<file> swift test --filter
    /// DictionaryMatcherTests` runs the matcher over real transcripts and prints every change it
    /// makes, to judge by eye, with its time per transcript. The folder holds manifest.jsonl,
    /// each take's live transcript as `live`, and hyp/*.jsonl, engine transcripts as `text`; the
    /// file is a vocabulary as --export-vocabulary writes it. Neither is in the repo: they are the
    /// person's own.
    @Test(
        "real transcripts, judged by eye",
        .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_DICTIONARY_CHECK"] != nil))
    func realTranscripts() throws {
        struct Exported: Decodable {
            let words: [String]
            let replacements: [Replacement]?
        }
        let environment = ProcessInfo.processInfo.environment
        let folder = URL(filePath: try #require(environment["AWAAZ_DICTIONARY_CHECK"]))
        let wordsFile = URL(filePath: try #require(environment["AWAAZ_DICTIONARY_WORDS"]))
        let exported = try JSONDecoder().decode(Exported.self, from: Data(contentsOf: wordsFile))
        let words = exported.words
        let started = ContinuousClock.now
        let matcher = DictionaryMatcher(words: words, replacements: exported.replacements ?? [])
        print("matcher for \(words.count) words built in \(ContinuousClock.now - started)")
        var sources: [(name: String, file: URL, field: String)] = [
            ("live", folder.appending(path: "manifest.jsonl"), "live")
        ]
        let hypotheses = folder.appending(path: "hyp")
        for file in try FileManager.default.contentsOfDirectory(atPath: hypotheses.path()).sorted()
        where file.hasSuffix(".jsonl") {
            sources.append((file, hypotheses.appending(path: file), "text"))
        }
        var count = 0
        var changed = 0
        var total = Duration.zero
        var slowest = Duration.zero
        for source in sources {
            let lines = try String(contentsOf: source.file, encoding: .utf8).split(separator: "\n")
            for line in lines {
                let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
                guard let take = object as? [String: Any], let text = take[source.field] as? String
                else { continue }
                let clock = ContinuousClock.now
                let corrected = matcher.correct(text)
                let elapsed = ContinuousClock.now - clock
                total += elapsed
                slowest = max(slowest, elapsed)
                count += 1
                guard corrected != text else { continue }
                changed += 1
                let id = (take["id"] as? String)?.prefix(8) ?? ""
                print("CHANGE \(source.name) \(id)\n  - \(text)\n  + \(corrected)")
            }
        }
        print(
            "\(changed) of \(count) transcripts changed, \(total / max(count, 1)) each on average, "
                + "\(slowest) at most")
    }
}
