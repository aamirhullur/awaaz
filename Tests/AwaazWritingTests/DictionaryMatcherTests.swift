import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

@Suite struct DictionaryMatcherTests {
    /// Words from real takes the live engine got wrong, plus a few that look like common words.
    private let matcher = DictionaryMatcher(words: [
        "K7 Code", "Aetme", "cvix", "Claude", "ChatGPT", "CLAUDE.md", "Tidefield", "worktree",
        "Kelvin", "Xcode", "Unified", "Meadow", "Zabcorp", "Codex", "Parazeet", "Claude Code",
        "Beamdock", "Cursor", "Chrome", "Qorra",
    ])

    @Test(
        "runs spelled like a dictionary word, or a near miss that sounds the same, become it",
        arguments: [
            ("So K7 code has its own MCP", "So K7 Code has its own MCP"),
            ("log into Etme and check", "log into Aetme and check"),
            ("open it in see vix", "open it in cvix"),
            ("open it in c vix", "open it in cvix"),
            ("See vix is open", "Cvix is open"),
            ("ask Chat QRX", "ask ChatQRX"),
            ("ask chat-qrx", "ask ChatQRX"),
            ("check tide field", "check Tidefield"),
            ("make a work tree", "make a worktree"),
            ("Work tree first", "Worktree first"),
            ("was using beamdock today", "was using Beamdock today"),
            ("was using beamdck", "was using Beamdock"),
            ("do the G7 code MCP", "do the K7 Code MCP"),
            ("a zab corp test", "a Zabcorp test"),
            ("a para zeet model", "a Parazeet model"),
            ("Open the Claude MD file in K7 code", "Open the CLAUDE.md file in K7 Code"),
            ("then claude code, then claude", "then Claude Code, then claude"),
            ("log into Etme's portal", "log into Aetme's portal"),
        ])
    func corrects(text: String, expected: String) {
        #expect(matcher.correct(text) == expected)
    }

    /// Parakeet wrote Fivetrox as "5trox", "5 trox" and "5TROX" in one day (2026-11-16), after a
    /// fix had added fivetrox to the dictionary, and only "five trox" came out right.
    @Test(
        "a digit is read as the word it says, so a run spelled with one becomes the word",
        arguments: [
            ("we moved off of 5trox and", "we moved off of fivetrox and"),
            ("This is what our 5trox looks like", "This is what our fivetrox looks like"),
            ("data we get from 5 trox", "data we get from fivetrox"),
            ("5trox is slow", "Fivetrox is slow"),
            ("research into 5TROX limits", "research into fivetrox limits"),
            ("it pasted five trox", "it pasted fivetrox"),
        ])
    func readsDigitsAsWords(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["fivetrox"]).correct(text) == expected)
    }

    @Test(
        "a run with a digit that does not say the dictionary word stays",
        arguments: ["we moved off of 6trox", "it is 5 now", "a 5 run", "5", "5trox5"])
    func leavesOtherDigitsAlone(text: String) {
        #expect(DictionaryMatcher(words: ["fivetrox", "Aetme"]).correct(text) == text)
    }

    @Test(
        "what is not clearly a dictionary word is left exactly as it is",
        arguments: [
            // Numbers are never a dictionary word, however close they sound.
            "It is 8 am", "Okay, I opened the 8 am.", "Eight am", "I opened the 8AM tab.",
            // Common words are never pulled to a similar dictionary word.
            "Is it in the cloud?", "I had a cold code review", "the codecs and the code",
            "Here comes the heroes", "my labor costs", "a gap corp test", "it's a parade",
            // A single common word is never recased, even when it is a dictionary word.
            "the unified plan", "go to meadow", "Unified is the engine", "the listening cursor",
            // Frequent names are in the common words too, so they are left as written, and a
            // dictionary word that is a common word has no near misses.
            "ping kelvin", "ask Claud", "chroma near zero",
            // A near miss never adds or drops a digit.
            "Qorra3 4B is the slowest",
            // Possessives and longer words around a dictionary word stay.
            "claude's reply", "Aetmes and Kelvins",
            // Words split by punctuation are not one run.
            "see, vix", "K7. Code", "see\nvix",
            // A sounded-out letter that leaves only common words is ordinary English.
            "open it in ex code",
            // Already right, or inside a longer word such as a file name or an address.
            "FLAYT.md and flayt.md", "kelvin.local", "see/vix",
            "K7 Code, Aetme, cvix and CLAUDE.md", "",
        ])
    func leavesAlone(text: String) {
        #expect(matcher.correct(text) == text)
    }

    /// The Dictionary page keeps words as replacements: what they write is matched too, here
    /// from a real dictionary on 2026-10-04.
    @Test(
        "a replacement's written side is a dictionary word",
        arguments: [
            ("check aivel first", "check oyvel first"),
            ("make a work tree", "make a worktree"),
            ("ask velto 4-2", "ask velto-4-2"),
            ("It is 8 now", "It is 8 now"),
        ])
    func replacementsWriteDictionaryWords(text: String, expected: String) {
        let replacements = [
            Replacement(spoken: "Ivel", written: "oyvel"),
            Replacement(spoken: "ozel", written: "oyvel"),
            Replacement(spoken: "loom deck", written: "loomdeck"),
            Replacement(spoken: "Velto42", written: "velto-4-2"),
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
            ("the word Abyss", "the word Abyss"),
            ("it was a vase", "it was a vase"),
            ("Avas is ready. Avas works", "Awaaz is ready. Awaaz works"),
            ("an email from Aitme", "an email from Aitme"),
        ])
    func accentMisses(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["awaaz", "ayvon"]).correct(text) == expected)
    }

    /// Parakeet's spellings of "flayt.md" in real takes, 2026-11-18: the name misheard, the
    /// ".md" kept.
    @Test(
        "a file name misheard in one part becomes the dictionary's file name",
        arguments: [
            ("update the float.md file", "update the flayt.md file"),
            ("open flit.md", "open flayt.md"),
            ("and flat.md too", "and flayt.md too"),
            ("Float.md first", "Flayt.md first"),
            ("is float.md's rule", "is flayt.md's rule"),
            // Other file names, separators and endings stay.
            ("building.md", "building.md"), ("agents.md", "agents.md"),
            ("teacups.md", "teacups.md"), ("float/md", "float/md"), ("float.mdx", "float.mdx"),
            ("float.com", "float.com"), ("fright.md", "fright.md"),
            // Spelled as the dictionary has it, in another case, it is what was meant.
            ("see Flayt.md", "see Flayt.md"),
            // Only a dictionary word written with the same punctuation is reached.
            ("see/vix", "see/vix"), ("see.vix", "see.vix"),
        ])
    func gluedNames(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["flayt.md", "cvix"]).correct(text) == expected)
    }

    @Test(
        "a file name needs one part spelled the same, and the rest to sound the same from the same letter, with as many beats",
        arguments: [
            "cloud.nodes",  // no part spelled the same
            "kloud.md",  // another first letter
            "collude.md",  // another number of beats
            "www.float.md",  // more parts
        ])
    func gluedNeedsEvidence(text: String) {
        #expect(DictionaryMatcher(words: ["flayt.md", "flayt.notes"]).correct(text) == text)
    }

    @Test("two glued dictionary words that sound alike never swap")
    func gluedDictionaryWordsStay() {
        let matcher = DictionaryMatcher(words: ["flayt.md", "float.md"])
        #expect(matcher.correct("float.md and flayt.md") == "float.md and flayt.md")
    }

    @Test("a misheard file name takes the dictionary's case")
    func gluedNameCase() {
        #expect(matcher.correct("edit float.md now") == "edit FLAYT.md now")
        #expect(matcher.correct("Float.md first") == "FLAYT.md first")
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
            matcher.correct("  Open the Claude MD file in K7   code!\n(Etme?)  ")
                == "  Open the CLAUDE.md file in K7 Code!\n(Aetme?)  ")
        #expect(
            matcher.correct("\"see vix\" -- then, Etme; done.") == "\"cvix\" -- then, Aetme; done.")
    }

    @Test("a near miss next to a common word replaces only the near miss")
    func nearMissKeepsNeighbours() {
        #expect(matcher.correct("the Etme plan") == "the Aetme plan")
        #expect(matcher.correct("a Etme") == "a Aetme")
        #expect(matcher.correct("into Etme") == "into Aetme")
    }

    @Test("an all-lowercase dictionary word follows the run's capitals")
    func lowercaseFollowsCapitals() {
        #expect(matcher.correct("SEE VIX now") == "CVIX now")
        #expect(matcher.correct("Tide field") == "Tidefield")
    }

    @Test("a common dictionary word is never made by joining common words")
    func commonTermsNeverJoin() {
        let matcher = DictionaryMatcher(words: ["Everyday", "Upmarsh"])
        #expect(matcher.correct("I run every day") == "I run every day")
        #expect(matcher.correct("post it on up marsh") == "post it on Upmarsh")
    }

    @Test("an empty dictionary changes nothing")
    func emptyDictionary() {
        #expect(DictionaryMatcher(words: []).correct("see vix in K7 code") == "see vix in K7 code")
        #expect(DictionaryMatcher(words: ["", " - "]).correct("see vix") == "see vix")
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
            ("Etme", "Aetme"), ("Claud", "Claude"), ("seevix", "SEE VIX"), ("phone", "fone"),
            ("knight", "night"), ("science", "sience"),
        ])
    func phoneticKeysMatch(lhs: String, rhs: String) {
        #expect(PhoneticKey.of(lhs) == PhoneticKey.of(rhs))
    }

    @Test(
        "words that sound different do not",
        arguments: [
            ("Kelvin", "kevin"), ("Parazeet", "parade"), ("cvix", "seevix"), ("bat", "pat"),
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
