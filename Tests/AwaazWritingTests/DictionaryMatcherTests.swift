import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

@Suite struct DictionaryMatcherTests {
    // ADR 0008 D96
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

    @Test(
        "a name passed in as an extra word catches the engine's near spellings of it",
        arguments: [
            ("Nattan said hi", "Natan said hi"),
            ("Natton said hi", "Natan said hi"),
            ("natan said hi", "Natan said hi"),
            ("Natan said hi", "Natan said hi"),
        ])
    func extraNames(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["Natan"]).correct(text) == expected)
    }

    // ADR 0008 D97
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
            "It is 8 now", "Okay, I opened the 8 now.", "Eight now", "I opened the 8NA tab.",
            "Is it in the cloud?", "I had a cold code review", "the codecs and the code",
            "Here comes the heroes", "my labor costs", "a gap corp test", "it's a parade",
            "the unified plan", "go to costco", "Unified is the engine", "the listening cursor",
            "ping hertz", "ask Claud", "chroma near zero",
            "Qwen3 4B is the slowest",
            "claude's reply", "Aednes and Hertzes",
            "see, mux", "T3. Code", "see\nmux",
            "open it in ex code",
            "CLAUDE.md and claude.md", "hertz.local", "see/mux",
            "T3 Code, Aedne, cmux and CLAUDE.md", "",
        ])
    func leavesAlone(text: String) {
        #expect(matcher.correct(text) == text)
    }

    // ADR 0008 D98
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

    // ADR 0008 D99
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

    // ADR 0008 D100
    @Test(
        "a file name misheard in one part becomes the dictionary's file name",
        arguments: [
            ("update the cloud.md file", "update the claude.md file"),
            ("open clot.md", "open claude.md"),
            ("and clod.md too", "and claude.md too"),
            ("Cloud.md first", "Claude.md first"),
            ("is cloud.md's rule", "is claude.md's rule"),
            ("building.md", "building.md"), ("agents.md", "agents.md"),
            ("longjobs.md", "longjobs.md"), ("cloud/md", "cloud/md"), ("cloud.mdx", "cloud.mdx"),
            ("cloud.com", "cloud.com"), ("crowd.md", "crowd.md"),
            ("see Claude.md", "see Claude.md"),
            ("see/mux", "see/mux"), ("see.mux", "see.mux"),
        ])
    func gluedNames(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["claude.md", "cmux"]).correct(text) == expected)
    }

    // ADR 0008 D128
    @Test(
        "capital letters said by name become the dictionary word they sound like",
        arguments: [
            ("MDA", "Emdia"),
            ("I met with MDA yesterday", "I met with Emdia yesterday"),
            ("MDA, can you share the deck?", "Emdia, can you share the deck?"),
            ("Thanks, MDA.", "Thanks, Emdia."),
            ("Thanks, MDA. See you", "Thanks, Emdia. See you"),
            ("(MDA) joined late", "(Emdia) joined late"),
            ("MDA's notes", "Emdia's notes"),
            ("ask M D A first", "ask Emdia first"),
            ("ask M-D-A first", "ask Emdia first"),
            ("send it to G M D A", "send it to Giemdia"),
            ("LNMDA", "Elenemdia"),
        ])
    func lettersSaidByName(text: String, expected: String) {
        let matcher = DictionaryMatcher(words: ["Emdia", "Giemdia", "Elenemdia", "Aedne", "qorvix"])
        #expect(matcher.correct(text) == expected)
    }

    @Test(
        "letters written with dots lose the last dot unless it ends the sentence",
        arguments: [
            ("I met M.D.A. yesterday", "I met Emdia yesterday"),
            ("I met M.D.A.", "I met Emdia."),
            ("Was it M.D.A.? Yes", "Was it Emdia? Yes"),
            ("M.D.A., can you", "Emdia, can you"),
            ("ping M.D.A\nthanks", "ping Emdia\nthanks"),
            ("ping M.D.A.\nthanks", "ping Emdia.\nthanks"),
            ("\"M.D.A.\" said hi", "\"Emdia\" said hi"),
            ("She said, \"I met M.D.A.\"", "She said, \"I met Emdia.\""),
            ("(I met M.D.A.) Then lunch", "(I met Emdia.) Then lunch"),
            ("I met M.D.A... and then", "I met Emdia... and then"),
        ])
    func dottedLetters(text: String, expected: String) {
        #expect(DictionaryMatcher(words: ["Emdia"]).correct(text) == expected)
    }

    @Test(
        "initials right before a capitalized word are a person's and stay",
        arguments: [
            "J.R.R. Tavelmoor wrote it.", "Ask M.D.A. Smith first.", "by M.D.A Smith",
            "I met M.D.A. Then lunch", "J R R Tavelmoor wrote it", "JRR Tavelmoor",
            "Ask MDA Smith first.",
        ])
    func initialsStay(text: String) {
        #expect(DictionaryMatcher(words: ["Jaarar", "Emdia"]).correct(text) == text)
    }

    @Test(
        "letters match only as a whole run, never beside more single letters or joined to a digit",
        arguments: [
            "Set the value to MDA-2.", "Set it to 2-MDA.", "X Y Z M D A", "M D A B",
            "the MDA I met", String(repeating: "M D A ", count: 3200), "An MDA-based plan.",
            "Is it MDA-compliant?", "a non-MDA plan",
        ])
    func wholeRunsOnly(text: String) {
        #expect(DictionaryMatcher(words: ["Emdia"]).correct(text) == text)
    }

    @Test(
        "a well-known acronym stays, though the dictionary has the word its letters said by name spell",
        arguments: [
            ("Our KPI rose again.", "KPI"), ("Ask the AGI question.", "AGI"),
            ("Ping the CTO today.", "CTO"), ("Start with EDA first.", "EDA"),
            ("Dates are TBA for now.", "TBA"), ("The SLA is tight.", "SLA"),
            ("Page the SRE now.", "SRE"), ("DAU went up.", "DAU"),
            ("We use ADT for alarms.", "ADT"), ("Sign the DPA today.", "DPA"),
            ("The SMB plan is cheaper.", "SMB"), ("Follow the SOP.", "SOP"),
            ("It is BAU for now.", "BAU"), ("Book the HRA.", "HRA"),
            ("Ship it OTA tonight.", "OTA"), ("UAT starts Monday.", "UAT"),
            ("The DAG failed.", "DAG"), ("What is the IRR?", "IRR"),
            ("Is it a ZK proof?", "ZK"), ("Ask the CNA today.", "CNA"),
        ])
    func knownAcronymsStay(text: String, acronym: String) {
        let word = DictionaryMatcher.reading(of: acronym.lowercased()).capitalized
        #expect(word.count > acronym.count)
        #expect(DictionaryMatcher(words: [word]).correct(text) == text)
    }

    @Test(
        "letters reach a dictionary word only when their names spell it, never by a near miss",
        arguments: [
            "Our AML checks passed.", "The RTI fix is in.", "RTE is down again.",
            "Send the EDI file.", "Open the EHR now.", "Ask the DBA first.",
        ])
    func lettersNeedAnExactSpelling(text: String) {
        let matcher = DictionaryMatcher(words: ["Emel", "Arti", "Edie", "Achar", "Tibia"])
        #expect(matcher.correct(text) == text)
    }

    @Test(
        "letters reach only the dictionary, so a screen word never takes them and keeping leaves them"
    )
    func lettersNeverReachScreenWords() {
        let onScreen = "I asked Emdia about it, then Emdia answered"
        let screenOnly = DictionaryMatcher(
            words: ["Vantor"], replacements: [], screen: ScreenWords(text: onScreen))
        #expect(screenOnly.correct("ask MDA now") == "ask MDA now")
        let both = DictionaryMatcher(
            words: ["Emdia"], replacements: [],
            screen: ScreenWords(text: "I asked Clowd about it, then Clowd answered"))
        #expect(both.correct("ask MDA and cloud") == "ask Emdia and Clowd")
        #expect(both.correct("ask MDA and cloud") { _, _ in true } == "ask Emdia and cloud")
    }

    @Test(
        "letters reach a dictionary word only as it is written, never by a spelling of its sounds",
        arguments: ["Ask MDA first.", "ask M D A first", "I met M.D.A. yesterday"])
    func lettersNeedTheWrittenWord(text: String) {
        #expect(DictionaryMatcher(words: ["Mdia"]).correct(text) == text)
    }

    @Test("a lowercase dictionary word reached by letters takes a capital only to start a sentence")
    func lettersFollowTheSentence() {
        let matcher = DictionaryMatcher(words: ["emdia"])
        #expect(matcher.correct("met MDA today") == "met emdia today")
        #expect(matcher.correct("MDA is here") == "Emdia is here")
    }

    @Test(
        "letters are said by name only as two to five capitals, in one word or one letter a word",
        arguments: ["mda", "Mda", "MDa", "M DA", "MD A", "MDA5", "KLNMDA"])
    func lettersNeedTheirShape(text: String) {
        let matcher = DictionaryMatcher(words: ["Emdia", "Kaelenemdia"])
        #expect(matcher.correct(text) == text)
    }

    @Test(
        "an acronym stays unless its letters said by name sound like a dictionary word",
        arguments: [
            "API", "AWS", "CEO", "PR", "iOS", "URL", "SQL", "MCP", "SDK", "CLI", "LLM", "GPT",
            "CSV", "JSON", "KPI", "NPM", "SVG", "HTML", "UI", "UX", "AI", "ML", "VM", "DM", "ID",
            "CTO", "GCP", "PRD", "RDS", "CPU", "CI", "CRM", "VPN", "SFTP", "AGI", "TBD", "TBA",
            "EOD", "ETA", "FYI", "OKR", "QA", "SRE", "SLA", "KT", "KC", "IV", "EV", "CC", "DJ",
            "LNA", "MLE", "LX", "RT", "LN", "NV", "RD", "M L", "K T", "C.T.O.", "P.R.",
        ])
    func acronymsStay(acronym: String) {
        let matcher = DictionaryMatcher(words: [
            "Q7 Desk", "Aedne", "qorvix", "Corvane", "ChatQRX", "CORVANE.md", "Wirelume", "Herrow",
            "Buildora", "Gabcorp", "Scribex", "Wrenlet", "Beamdock", "Qorra", "Emdia", "Pierre",
            "Saad",
            "Josip", "Debi", "Pierette", "Emil", "Emel", "Kati", "Katie", "Casey", "Cici", "Evi",
            "Ivy", "Esme", "Evie", "Cece", "Deejay", "Dija", "Elsa", "Alex", "Elena", "Emily",
            "Ellie", "Artie", "Ellen",
        ])
        for text in [acronym, "Ask the \(acronym) about it.", "\(acronym), then lunch"] {
            #expect(matcher.correct(text) == text)
        }
    }

    @Test("a dictionary word that is itself an acronym matches as it did")
    func dictionaryAcronyms() {
        let matcher = DictionaryMatcher(words: ["MCP", "RDS", "Emdia"])
        #expect(matcher.correct("the M C P server") == "the MCP server")
        #expect(matcher.correct("the mcp server") == "the MCP server")
        #expect(matcher.correct("an RDS database") == "an RDS database")
        let both = DictionaryMatcher(words: ["MDA", "Emdia"])
        #expect(both.correct("the MDA for iron") == "the MDA for iron")
        #expect(both.correct("the M D A for iron") == "the MDA for iron")
        #expect(both.correct("the M.D.A. for iron") == "the M.D.A. for iron")
    }

    @Test(
        "letters stay when they are a word of a dictionary entry or replacement, with or without a plural s",
        arguments: [
            (["Emdia", "MDAs"], []), (["Emdia", "MDA guidelines"], []),
            (["Emdia"], [Replacement(spoken: "MDAs", written: "amounts")]),
            (["Emdia"], [Replacement(spoken: "MDA guidelines", written: "daily guidelines")]),
        ] as [([String], [Replacement])])
    func entryWordsHoldLetters(words: [String], replacements: [Replacement]) {
        let matcher = DictionaryMatcher(words: words, replacements: replacements)
        for text in ["the MDA for iron", "the M D A for iron", "the M.D.A. for iron"] {
            #expect(matcher.correct(text) == text)
        }
    }

    @Test(
        "a file name needs one part spelled the same, and the rest to sound the same from the same letter, with as many beats",
        arguments: [
            "cloud.nodes",
            "kloud.md",
            "collude.md",
            "www.cloud.md",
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

    struct HeardName: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let matcher: DictionaryMatcher
        let heard: String
        let written: String
        let adaptsCase: Bool

        func capitalized(_ text: String) -> String {
            text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    static let heardNames = [
        HeardName(
            testDescription: "a glued file name", matcher: DictionaryMatcher(words: ["kestrel.md"]),
            heard: "kestral.md", written: "kestrel.md", adaptsCase: true),
        HeardName(
            testDescription: "a cased word heard in two parts",
            matcher: DictionaryMatcher(words: ["Zentrel"]), heard: "zen trel", written: "Zentrel",
            adaptsCase: false),
        HeardName(
            testDescription: "a replacement",
            matcher: DictionaryMatcher(
                words: [], replacements: [Replacement(spoken: "zen trel", written: "zentrel")]),
            heard: "zen trel", written: "zentrel", adaptsCase: true),
    ]

    @Test(
        "every replacement path survives each form a name takes in a sentence",
        arguments: heardNames)
    func everyFormOfAHeardName(name: HeardName) {
        let (heard, written) = (name.heard, name.written)
        let capital = name.adaptsCase ? name.capitalized(written) : written
        let capitals = name.adaptsCase ? written.uppercased() : written
        #expect(name.matcher.correct("open \(heard) now") == "open \(written) now")
        #expect(name.matcher.correct("\(name.capitalized(heard)) first") == "\(capital) first")
        #expect(name.matcher.correct("is \(heard)'s rule") == "is \(written)'s rule")
        // ADR 0008 D60
        #expect(name.matcher.correct("see \(heard.uppercased()) now") == "see \(capitals) now")
        #expect(
            name.matcher.correct("fix \(heard) and \(heard)") == "fix \(written) and \(written)")
        #expect(
            name.matcher.correct("fix \(written) and \(heard)") == "fix \(written) and \(written)")
        #expect(name.matcher.correct("see \(written) now") == "see \(written) now")
    }

    @Test("two misheard forms of one glued name on a line both take the name")
    func twoMisheardGluedForms() {
        #expect(
            DictionaryMatcher(words: ["kestrel.md"]).correct("fix kestral.md and kestrol.md")
                == "fix kestrel.md and kestrel.md")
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

    // ADR 0013 D300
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
