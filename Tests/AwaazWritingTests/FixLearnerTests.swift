import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

/// A spell checker that knows only the misspellings it is given.
private struct FakeSpellChecker: SpellChecking {
    var misspelled: [String: [String]] = [:]
    /// The words it knows; none by default, so a heard word counts as a mishearing.
    var known: Set<String> = []

    func guesses(forMisspelled word: String) -> [String]? {
        misspelled[word]
    }

    func knows(_ word: String) -> Bool {
        known.contains(word)
    }
}

@Suite struct FixLearnerTests {
    private static let now = Date(timeIntervalSinceReferenceDate: 780_000_000)
    private static let take = UUID()
    private static let english = Locale(identifier: "en_US")

    /// What a take that heard `transcript` pastes, with `knowledge`'s rules and words.
    private static func shaped(_ transcript: String, _ knowledge: FixKnowledge) -> ShapedText {
        Shaper(replacements: knowledge.typed + knowledge.learned, snippets: knowledge.snippets)
            .shapedWithProvenance(
                transcript, mode: .dictate,
                dictionary: DictionaryMatcher(
                    words: knowledge.words, replacements: knowledge.typed + knowledge.learned))
    }

    /// The decisions for the person changing what `heard` pasted into `after`.
    private func decide(
        _ heard: String, _ after: String, knowing knowledge: FixKnowledge = FixKnowledge(),
        locale: Locale = english, fromFallback: Bool = false, fromWritingMode: Bool = false,
        spelling: FakeSpellChecker = FakeSpellChecker()
    ) -> [FixDecision] {
        let shaped = Self.shaped(heard, knowledge)
        let fix = ObservedFix(
            before: shaped.text, after: after, shaped: shaped, takeID: Self.take, locale: locale,
            fromFallback: fromFallback, fromWritingMode: fromWritingMode, at: Self.now)
        return FixLearner(spellChecker: spelling).decide(fix, knowing: knowledge).map(\.decision)
    }

    private static func transcript(_ text: String, daysAgo: Double) -> HeardTranscript {
        HeardTranscript(
            takeID: UUID(), startedAt: now.addingTimeInterval(-daysAgo * 86_400), text: text)
    }

    private static func pending(
        _ heard: String, _ written: String, daysAgo: Double = 1, take: UUID = UUID()
    ) -> PendingFix {
        PendingFix(
            heard: heard, written: written, takeID: take,
            at: now.addingTimeInterval(-daysAgo * 86_400))
    }

    // MARK: Learning

    @Test func oneFixOfAnUncommonHeardWordLearns() {
        #expect(
            decide("log into Edne and check the claim", "log into Aedne and check the claim")
                == [.learn(heard: "edne", written: "Aedne", kind: .oneFix)])
    }

    /// Real fixes, 2026-10-04: the engine hears "awaaz" with a "v".
    @Test func realFixesOfAwaazFromTheFirstTry() {
        #expect(
            decide(
                "So you're saying now this should work with Avas",
                "So you're saying now this should work with awaaz?")
                == [.learn(heard: "avas", written: "awaaz", kind: .oneFix)])
        // The real spell checker flags awaaz and suggests far common words: not a typo.
        #expect(
            decide(
                "So you're saying now this should work with Avas",
                "So you're saying now this should work with awaaz?",
                spelling: FakeSpellChecker(misspelled: ["awaaz": ["awaits", "away"]]))
                == [.learn(heard: "avas", written: "awaaz", kind: .oneFix)])
        // codec is a real word, an audio format: one fix to Codex is not enough.
        #expect(
            decide(
                "the only reason is the codec computer use",
                "the only reason is the codex computer use",
                spelling: FakeSpellChecker(known: ["codec"]))
                == [.pending(heard: "codec", written: "codex", reason: .needsSecondFix)])
        // Abbas is a common name: no rule that rewrites every Abbas, awaaz joins as a word.
        #expect(
            decide(
                "I am trying to reword the word Abbas but I don't think anything is happening",
                "I am trying to reword the word awaaz but I don't think anything is happening")
                == [.reject(.addWrittenAsWord("awaaz", because: .commonHeard))])
    }

    @Test func aPossessiveIsStrippedFromBothSides() {
        #expect(
            decide("check Edne's portal for the claim", "check Aedne's portal for the claim")
                == [.learn(heard: "edne", written: "Aedne", kind: .oneFix)])
        #expect(
            decide("check Edne portal for the claim", "check Edne's portal for the claim")
                == [.reject(.formattingOnly)])
    }

    @Test func aPluralIsKeptOnBothSides() {
        #expect(
            decide("both Ednes sent the claim today", "both Aednes sent the claim today")
                == [.learn(heard: "ednes", written: "Aednes", kind: .oneFix)])
        #expect(
            decide("the postgres server is down again", "the Postgres server is down again")
                == [.learn(heard: "postgres", written: "Postgres", kind: .oneFix)])
    }

    @Test func aFixInAMatcherWordIsAMisfireNotAnInverseRule() {
        let knowledge = FixKnowledge(words: ["Aedne"])
        #expect(Self.shaped("log into Edne and check the claim", knowledge).text.contains("Aedne"))
        #expect(
            decide(
                "log into Edne and check the claim", "log into Edne and check the claim",
                knowing: knowledge) == [.misfire(.matcher(term: "Aedne"), typed: "Edne")])
    }

    @Test func aFixInARuleIsAMisfire() {
        let rule = Replacement(spoken: "post grass", written: "Postgres")
        #expect(
            decide(
                "the post grass server is down again today",
                "the post grass server is down again today", knowing: FixKnowledge(learned: [rule]))
                == [.misfire(.replacement(rule), typed: "post grass")])
    }

    @Test func recasingWhatARuleWroteIsNeither() {
        let rule = Replacement(spoken: "see mux", written: "cmux")
        #expect(
            decide(
                "open see mux and the other pane", "open CMUX and the other pane",
                knowing: FixKnowledge(typed: [rule])) == [.reject(.ruleCaseOnly)])
    }

    @Test func aSnippetIsNeverLearnedFrom() {
        let knowledge = FixKnowledge(
            snippets: [Snippet(trigger: "my email", text: "sam at example dot com")])
        #expect(
            decide(
                "send it to my email please and thanks",
                "send it to sam at exemple dot com please and thanks", knowing: knowledge)
                == [.reject(.snippet)])
    }

    @Test func wordsAcrossARemovedWordWereNotHeardTogether() {
        let knowledge = FixKnowledge(typed: [Replacement(spoken: "um", written: "")])
        #expect(
            decide(
                "we use Zed um Fokus for the editor now",
                "we use Zedfokus for the editor now", knowing: knowledge)
                == [.reject(.notHeardTogether)])
    }

    // MARK: Heard side

    @Test func aWordThatSoundsDifferentIsNotAdded() {
        // A rewrite, not a mishearing: the typed word is nothing like what was heard.
        #expect(
            decide(
                "tell a mirror the build is ready now", "tell Grafana the build is ready now")
                != [.reject(.addWrittenAsWord("Grafana", because: .commonHeard))])
        // A pair the person put on never learn is not added as a word either.
        let never = FixKnowledge(
            neverLearn: [NeverLearnPair(heard: "a mirror", written: "Amire", reason: .undoneTwice)])
        #expect(
            decide(
                "tell a mirror the build is ready now", "tell Amire the build is ready now",
                knowing: never)
                != [.reject(.addWrittenAsWord("Amire", because: .commonHeard))])
    }

    @Test func aPairOnNeverLearnIsNotLearnedAsAPhrase() {
        let other = UUID()
        let never = FixKnowledge(
            neverLearn: [NeverLearnPair(heard: "a mirror", written: "Amire", reason: .undoneTwice)],
            pending: [
                Self.pending("tell a mirror", "tell Amire", take: other),
                Self.pending("tell a mirror", "tell Amire", daysAgo: 2),
            ])
        #expect(
            decide(
                "tell a mirror the build is ready now", "tell Amire the build is ready now",
                knowing: never) == [.reject(.neverLearn)])
    }

    @Test(
        "a common heard word never becomes a rule",
        arguments: [
            ("this is thick enough for now", "this is theek enough for now", "theek"),
            ("ping Rita about the release plan", "ping Ritha about the release plan", "Ritha"),
            ("tell a mirror the build is ready now", "tell Amire the build is ready now", "Amire"),
            (
                "the post grass server is down again today",
                "the Postgres server is down again today", "Postgres"
            ),
        ])
    func commonHeardOffersTheWrittenWord(heard: String, after: String, written: String) {
        #expect(
            decide(heard, after) == [.reject(.addWrittenAsWord(written, because: .commonHeard))])
    }

    @Test(
        "a homophone of a common word waits for repeated fixes, with the word before it",
        arguments: [
            (
                "clear the cash before you build it", "clear the cache before you build it",
                "the cash", "the cache"
            ),
            (
                "I put it over their by the door", "I put it over there by the door",
                "over their", "over there"
            ),
            (
                "send it to Mark before lunch today", "send it to Marc before lunch today",
                "to mark", "to Marc"
            ),
            (
                "send it to John before lunch today", "send it to Jon before lunch today",
                "to john", "to Jon"
            ),
        ])
    func homophonesWaitForRepeatedFixes(
        heard: String, after: String, phrase: String, written: String
    ) {
        #expect(
            decide(heard, after)
                == [.pending(heard: phrase, written: written, reason: .needsRepeatedFix)])
    }

    @Test func aCommonWordAloneNeverBecomesARule() {
        // Punctuation on both sides: no word heard with it, so nothing to learn it with.
        #expect(
            decide(
                "check the logs, cash. Then rebuild it", "check the logs, cache. Then rebuild it")
                == [.reject(.commonHeard)])
        // The word beside it came from a rule, so was not heard with it.
        let knowledge = FixKnowledge(typed: [Replacement(spoken: "clean", written: "purge")])
        #expect(
            decide(
                "first clean, cash then rebuild it", "first purge, cache then rebuild it",
                knowing: knowledge)
                == [.pending(heard: "cash then", written: "cache then", reason: .needsRepeatedFix)])
        #expect(
            decide(
                "first clean cash, then rebuild it", "first purge cache, then rebuild it",
                knowing: knowledge) == [.reject(.commonHeard)])
    }

    /// A real fix, 2026-10-07: the engine ran an "and" into the next word, and
    /// the fix was learned as a rule and shown as "Added to your dictionary". Now it only waits,
    /// with a word beside it, for the engine to write the same run of sounds the same way again.
    @Test func wordsRunTogetherTeachNothingFromOneFix() {
        #expect(
            decide(
                "what do you think about packaging this unproductionalizing this",
                "what do you think about packaging this and productionalizing this")
                == [
                    .pending(
                        heard: "this unproductionalizing", written: "this and productionalizing",
                        reason: .needsRepeatedFix)
                ])
        // At a sentence start the everyday word only takes over the pasted word's capital, and
        // a word across a full stop is no neighbour.
        #expect(
            decide(
                "we could package this. Unproductionalizing it comes after that though",
                "we could package this. And productionalizing it comes after that though")
                == [
                    .pending(
                        heard: "unproductionalizing it", written: "and productionalizing it",
                        reason: .needsRepeatedFix)
                ])
        #expect(
            decide(
                "we could package this. Unproductionalizing, it comes after that though",
                "we could package this. And productionalizing, it comes after that though")
                == [.reject(.everydayWritten)])
        // An everyday word that was heard is part of the spelling.
        #expect(
            decide(
                "ask in the clawd code channel about the build",
                "ask in the clawde code channel about the build")
                == [.learn(heard: "clawd", written: "clawde", kind: .oneFix)])
        #expect(
            decide(
                "ask in the clawd code channel about the build",
                "ask in the Clawde code. channel about the build")
                == [.learn(heard: "clawd", written: "Clawde", kind: .oneFix)])
        // A name of two words keeps its everyday word, which has a capital of its own.
        #expect(
            decide(
                "ask in the claud coad channel about the build",
                "ask in the Claude Code channel about the build")
                == [.learn(heard: "claud coad", written: "Claude Code", kind: .oneFix)])
    }

    @Test func aSecondFixOfACommonWordStillTeachesNothing() {
        let knowledge = FixKnowledge(pending: [
            Self.pending("the cash", "the cache"), Self.pending("cash", "cache"),
        ])
        #expect(
            decide(
                "clear the cash before you build it", "clear the cache before you build it",
                knowing: knowledge)
                == [.pending(heard: "the cash", written: "the cache", reason: .needsRepeatedFix)])
    }

    // MARK: Repeated fixes of common words

    /// Real takes, 2026-10-19: "squash merge it" comes up all the time, and the
    /// engine hears "merge" as words common English is full of.
    @Test func squashMergeIsLearnedInTheThirdTake() {
        let first = decide(
            "Yes, you can squash more jet now", "Yes, you can squash merge now")
        #expect(
            first == [
                .pending(
                    heard: "squash more jet", written: "squash merge", reason: .needsRepeatedFix)
            ])
        let once = FixKnowledge(pending: [Self.pending("squash more jet", "squash merge")])
        #expect(
            decide("Okay, so squash more jet it", "Okay, so squash merge it", knowing: once)
                == [
                    .pending(
                        heard: "squash more jet", written: "squash merge",
                        reason: .needsRepeatedFix)
                ])
        let twice = FixKnowledge(pending: [
            Self.pending("squash more jet", "squash merge", daysAgo: 3),
            Self.pending("squash more jet", "squash merge", daysAgo: 1),
        ])
        #expect(
            decide("fine then squash more jet it", "fine then squash merge it", knowing: twice)
                == [.learn(heard: "squash more jet", written: "squash merge", kind: .repeatedFix)])
        // Two fixes in the same take are one.
        let sameTake = FixKnowledge(pending: [
            Self.pending("squash more jet", "squash merge", take: Self.take),
            Self.pending("squash more jet", "squash merge"),
        ])
        #expect(
            decide("fine then squash more jet it", "fine then squash merge it", knowing: sameTake)
                == [
                    .pending(
                        heard: "squash more jet", written: "squash merge",
                        reason: .needsRepeatedFix)
                ])
        let march = FixKnowledge(pending: [
            Self.pending("squash march", "squash merge", daysAgo: 9),
            Self.pending("squash march", "squash merge", daysAgo: 2),
        ])
        #expect(
            decide(
                "you can squash march. Then ship it", "you can squash merge. Then ship it",
                knowing: march)
                == [.learn(heard: "squash march", written: "squash merge", kind: .repeatedFix)])
        // Real fixes, 2026-10-21 and 2026-10-22: the "it" the engine ran into
        // the mishearing goes back too.
        let mergeIt = FixKnowledge(pending: [
            Self.pending("squash more jet", "squash merge it", daysAgo: 4),
            Self.pending("squash more jet", "squash merge it", daysAgo: 2),
        ])
        #expect(
            decide(
                "Yes, squash more jet and clean it up", "Yes, squash merge it and clean it up",
                knowing: mergeIt)
                == [
                    .learn(heard: "squash more jet", written: "squash merge it", kind: .repeatedFix)
                ])
        #expect(
            decide("I'm good to squash merchet", "I'm good to squash merge it")
                == [
                    .pending(
                        heard: "squash merchet", written: "squash merge it",
                        reason: .needsRepeatedFix)
                ])
        // One sound apart is close enough when the fix repeats; two is another word.
        #expect(
            decide("you can squash mode now", "you can squash merge now")
                == [.reject(.soundsDifferent)])
    }

    /// Real takes, 2026-10-12 to 2026-10-26: the engine hears "ayvon" as the name Evan, the
    /// matcher never rewrites a common word, and each fix only offered "ayvon", already a
    /// dictionary word, so seventeen fixes taught nothing.
    @Test func aCommonWordFixedIntoADictionaryWordIsLearnedInTheThirdTake() {
        let words = ["ayvon"]
        let first = decide(
            "check the git status of my evan notes please",
            "check the git status of my ayvon notes please",
            knowing: FixKnowledge(words: words))
        #expect(
            first == [
                .pending(heard: "my evan", written: "my ayvon", reason: .needsRepeatedFix)
            ])
        let twice = FixKnowledge(
            words: words,
            pending: [
                Self.pending("my evan", "my ayvon", daysAgo: 3),
                Self.pending("my evan", "my ayvon", daysAgo: 1),
            ])
        #expect(
            decide(
                "are there any worktrees in my evan notes",
                "are there any worktrees in my ayvon notes", knowing: twice)
                == [.learn(heard: "my evan", written: "my ayvon", kind: .repeatedFix)])
        // Not yet a dictionary word: the first fix still offers it.
        #expect(
            decide(
                "check the git status of my evan notes please",
                "check the git status of my ayvon notes please")
                == [.reject(.addWrittenAsWord("ayvon", because: .commonHeard))])
    }

    @Test func aCapitalTheRuleBringsBackIsLowered() {
        #expect(
            decide(
                "March it now and then ship the release",
                "Merge it now and then ship the release")
                == [.pending(heard: "march it", written: "merge it", reason: .needsRepeatedFix)])
    }

    @Test func commonWordsLeftAsHeardAreNeverLearned() {
        let fixes = (1...3).map {
            Self.pending("squash march", "squash merge", daysAgo: Double($0))
        }
        // Three fixes and one take left as heard: three in four is short of four in five.
        let left = FixKnowledge(
            pending: Array(fixes.prefix(2)),
            transcripts: [Self.transcript("then squash march it", daysAgo: 5)])
        #expect(
            decide("you can squash march now", "you can squash merge now", knowing: left)
                == [.pending(heard: "squash march", written: "squash merge", reason: .fixRatio)])
        // Eight fixes outweigh one.
        var many = left
        many.pending += (4...8).map {
            Self.pending("squash march", "squash merge", daysAgo: Double($0))
        }
        #expect(
            decide("you can squash march now", "you can squash merge now", knowing: many)
                == [.learn(heard: "squash march", written: "squash merge", kind: .repeatedFix)])
        // Past the window, takes that would change still count against the rule: two do not
        // stop it, three do, where an uncommon word allows ten.
        let old = (0..<3).map { Self.transcript("squash march it", daysAgo: 40 + Double($0)) }
        #expect(
            decide(
                "you can squash march now", "you can squash merge now",
                knowing: FixKnowledge(pending: fixes, transcripts: Array(old.prefix(2))))
                == [.learn(heard: "squash march", written: "squash merge", kind: .repeatedFix)])
        #expect(
            decide(
                "you can squash march now", "you can squash merge now",
                knowing: FixKnowledge(pending: fixes, transcripts: old))
                == [.reject(.blastRadius(3))])
    }

    /// The case the gate is for: "read" fixed to "reed" a few times, and "read" said and meant
    /// in takes all around them.
    @Test func readIsNeverRewrittenToReed() {
        let fixes = (1...5).map { Self.pending("to read", "to reed", daysAgo: Double($0)) }
        let said = (0..<4).map { Self.transcript("I want to read it first", daysAgo: Double($0)) }
        #expect(
            decide(
                "I want to read the review today", "I want to reed the review today",
                knowing: FixKnowledge(pending: fixes, transcripts: said))
                == [.reject(.blastRadius(4))])
        // "read" said in other phrases counts too: six fixes of "to read" and two takes of
        // "read" left as heard is short of four in five.
        let elsewhere = [
            Self.transcript("I read it already", daysAgo: 2),
            Self.transcript("did you read the doc", daysAgo: 6),
        ]
        #expect(
            decide(
                "I want to read the review today", "I want to reed the review today",
                knowing: FixKnowledge(pending: fixes, transcripts: elsewhere))
                == [.pending(heard: "to read", written: "to reed", reason: .fixRatio)])
        #expect(
            decide(
                "I want to read the review today", "I want to reed the review today",
                knowing: FixKnowledge(pending: fixes, transcripts: Array(elsewhere.prefix(1))))
                == [.learn(heard: "to read", written: "to reed", kind: .repeatedFix)])
    }

    @Test func ritaAndRithaSoundAlikeByTheirSpelling() {
        #expect(PhoneticKey.of("rita") != PhoneticKey.of("ritha"))
        #expect(FixLearner.soundAlike("Rita", "Ritha") == true)
        #expect(FixLearner.soundAlike("Edne", "Aedne") == true)
        #expect(FixLearner.soundAlike("post grass", "Postgres") == true)
        #expect(FixLearner.soundAlike("Zorbo", "Pleffin") == false)
        // An empty key never matches, even another empty key.
        #expect(
            FixLearner.soundAlike("\u{0920}\u{0940}\u{0915}", "\u{0920}\u{0940}\u{0915}") == nil)
        #expect(FixLearner.soundAlike("15", "50") == nil)
    }

    // MARK: Digits, script, language

    @Test func digitsNeverTeachARule() {
        #expect(
            decide("we need 15 more chairs for the hall", "we need 50 more chairs for the hall")
                == [.reject(.digits)])
        #expect(
            decide("I called 8 now about the claim today", "I called Aedne about the claim today")
                == [.reject(.addWrittenAsWord("Aedne", because: .digits))])
    }

    @Test func aDigitFixOnNeverLearnOrATypoIsNotAdded() {
        let never = FixKnowledge(neverLearn: [NeverLearnPair(heard: "8 now", written: "Aedne")])
        #expect(
            decide(
                "I called 8 now about the claim today", "I called Aedne about the claim today",
                knowing: never) == [.reject(.neverLearn)])
        let written = FixKnowledge(
            neverLearn: [NeverLearnPair(heard: "gpt for oh", written: "gpt4o")])
        #expect(
            decide(
                "please switch the model over to gpt for oh for this run",
                "please switch the model over to gpt4o for this run", knowing: written)
                == [.reject(.neverLearn)])
        #expect(
            decide(
                "I called 8 now about the claim today", "I called Aeden about the claim today",
                spelling: FakeSpellChecker(misspelled: ["Aeden": ["Aedne", "Satan"]]))
                == [.reject(.typo)])
    }

    @Test func hinglishIsNeverLearned() {
        // A take heard in Hindi.
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                locale: Locale(identifier: "hi_IN")) == [.reject(.notEnglish)])
        // Across scripts.
        #expect(
            decide(
                "please book the Edne room for today",
                "please book the \u{090F}\u{091F}\u{0928}\u{093E} room for today")
                == [.reject(.otherScript)])
        // A Hindi word heard as a common English one.
        #expect(
            decide("haan this is thick for me now", "haan this is theek for me now")
                == [.reject(.addWrittenAsWord("theek", because: .commonHeard))])
    }

    @Test func neverFromTheFallbackEngineOrAWritingMode() {
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                fromFallback: true) == [.reject(.fallbackEngine)])
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                fromWritingMode: true) == [.reject(.writingMode)])
    }

    // MARK: Sound and typos

    @Test func wordsThatSoundDifferentAreAnEdit() {
        #expect(
            decide("log into Zorbo and check the claim", "log into Pleffin and check the claim")
                == [.reject(.soundsDifferent)])
    }

    @Test func aSwappedLetterTypoIsRejectedEvenCapitalised() {
        let spelling = FakeSpellChecker(misspelled: ["Aeden": ["Aedne", "Satan"]])
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aeden and check the claim",
                spelling: spelling) == [.reject(.typo)])
    }

    @Test func aLowercaseWordTheCheckerCorrectsToACommonWordIsATypo() {
        let spelling = FakeSpellChecker(misspelled: ["atena": ["athena", "arena"]])
        #expect(
            decide(
                "log into Edne and check the claim", "log into atena and check the claim",
                spelling: spelling) == [.reject(.typo)])
    }

    @Test func aCapitalisedNameTheCheckerDoesNotKnowIsNotATypo() {
        let spelling = FakeSpellChecker(misspelled: ["Aedne": ["Edne", "Aednes"]])
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                spelling: spelling) == [.learn(heard: "edne", written: "Aedne", kind: .oneFix)])
    }

    @Test func aMisspellingOfADictionaryWordIsATypo() {
        // The word joined the dictionary after the take, so the matcher did not write it.
        let shaped = Self.shaped("run kubctl on the cluster now", FixKnowledge())
        let fix = ObservedFix(
            before: shaped.text, after: "run Kubectll on the cluster now", shaped: shaped,
            takeID: Self.take, locale: Self.english, at: Self.now)
        let learner = FixLearner(
            spellChecker: FakeSpellChecker(misspelled: ["Kubectll": ["Kubectl"]]))
        #expect(
            learner.decide(fix, knowing: FixKnowledge(words: ["kubectl"])).map(\.decision)
                == [.reject(.typo)])
        #expect(
            learner.decide(fix, knowing: FixKnowledge()).map(\.decision)
                == [.learn(heard: "kubctl", written: "Kubectll", kind: .oneFix)])
    }

    // MARK: Case

    @Test func caseOnlyCountsForAnUncommonOrInnerCapitalForm() {
        #expect(
            decide("open the claude md file in the repo", "open the Claude MD file in the repo")
                == [.pending(heard: "claude md", written: "Claude MD", reason: .needsSecondFix)])
        #expect(
            decide("talk to mark later about the plan", "talk to Mark later about the plan")
                == [.reject(.caseOnlyCommon)])
    }

    @Test func caseOnlyOfAnUncommonHeardWordLearnsFromOneFix() {
        #expect(
            decide("the postgres server is down again", "the Postgres server is down again")
                == [.learn(heard: "postgres", written: "Postgres", kind: .oneFix)])
    }

    @Test func aSecondFixInAnotherTakeLearns() {
        let knowledge = FixKnowledge(pending: [Self.pending("claude md", "Claude MD")])
        #expect(
            decide(
                "open the claude md file in the repo", "open the Claude MD file in the repo",
                knowing: knowledge)
                == [.learn(heard: "claude md", written: "Claude MD", kind: .secondFix)])
    }

    @Test func aSecondFixInTheSameTakeOrTooLongAgoIsNotEnough() {
        for pending in [
            Self.pending("claude md", "Claude MD", take: Self.take),
            Self.pending("claude md", "Claude MD", daysAgo: 31),
        ] {
            #expect(
                decide(
                    "open the claude md file in the repo", "open the Claude MD file in the repo",
                    knowing: FixKnowledge(pending: [pending]))
                    == [.pending(heard: "claude md", written: "Claude MD", reason: .needsSecondFix)]
            )
        }
    }

    @Test func untouchedExposuresHoldBackASecondFix() {
        let fixed = Self.pending("claude md", "Claude MD")
        let knowledge = FixKnowledge(
            pending: [fixed],
            transcripts: [
                HeardTranscript(takeID: fixed.takeID, startedAt: fixed.at, text: "the claude md"),
                Self.transcript("edit claude md again", daysAgo: 3),
                // Older than the window: not an exposure, only part of the blast radius.
                Self.transcript("the claude md file", daysAgo: 60),
            ])
        #expect(
            decide(
                "open the claude md file in the repo", "open the Claude MD file in the repo",
                knowing: knowledge)
                == [.pending(heard: "claude md", written: "Claude MD", reason: .fixRatio)])
        var more = knowledge
        more.pending += (0..<3).map { _ in Self.pending("claude md", "Claude MD", daysAgo: 2) }
        #expect(
            decide(
                "open the claude md file in the repo", "open the Claude MD file in the repo",
                knowing: more)
                == [.learn(heard: "claude md", written: "Claude MD", kind: .secondFix)])
    }

    // MARK: Conflicts

    @Test func anotherSpellingResetsToTwoFixes() {
        let other = FixKnowledge(pending: [Self.pending("edne", "Aidne")])
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                knowing: other)
                == [.pending(heard: "edne", written: "Aedne", reason: .conflictingSpelling)])
        var both = other
        both.pending.append(Self.pending("edne", "Aedne"))
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                knowing: both) == [.learn(heard: "edne", written: "Aedne", kind: .secondFix)])
    }

    @Test(
        "conflicts with the dictionary reject",
        arguments: [
            (
                FixKnowledge(neverLearn: [NeverLearnPair(heard: "Edne", written: "AEDNE")]),
                FixRejection.neverLearn
            ),
            (
                FixKnowledge(typed: [Replacement(spoken: "EDNE", written: "Mount Edne")]),
                .typedRule(Replacement(spoken: "EDNE", written: "Mount Edne"))
            ),
            (
                FixKnowledge(learned: [Replacement(spoken: "edne", written: "Aedne")]),
                .alreadyLearned
            ),
            (
                FixKnowledge(typed: [Replacement(spoken: "aedne", written: "Aedne Inc")]),
                .writtenIsHeardSide
            ),
            (
                FixKnowledge(snippets: [Snippet(trigger: "Edne", text: "Mount Edne, Sicily")]),
                .snippetTrigger
            ),
        ])
    func conflictsReject(knowledge: FixKnowledge, rejection: FixRejection) {
        // The rules arrived after the take, so its text was shaped without them.
        let shaped = Self.shaped("log into Edne and check the claim", FixKnowledge())
        let fix = ObservedFix(
            before: shaped.text, after: "log into Aedne and check the claim", shaped: shaped,
            takeID: Self.take, locale: Self.english, at: Self.now)
        #expect(
            FixLearner(spellChecker: FakeSpellChecker()).decide(fix, knowing: knowledge).map(
                \.decision) == [.reject(rejection)])
    }

    @Test func aLearnedRuleWithAnotherSpellingNeedsTwoFixes() {
        let shaped = Self.shaped("log into Edne and check the claim", FixKnowledge())
        let fix = ObservedFix(
            before: shaped.text, after: "log into Aedne and check the claim", shaped: shaped,
            takeID: Self.take, locale: Self.english, at: Self.now)
        let knowledge = FixKnowledge(learned: [Replacement(spoken: "edne", written: "Edne Inc")])
        #expect(
            FixLearner(spellChecker: FakeSpellChecker()).decide(fix, knowing: knowledge).map(
                \.decision)
                == [.pending(heard: "edne", written: "Aedne", reason: .conflictingSpelling)])
    }

    @Test func aRuleThatWouldChangeManyPastTakesIsRejected() {
        let past = (0..<11).map { Self.transcript("Edne again", daysAgo: 40 + Double($0)) }
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                knowing: FixKnowledge(transcripts: past)) == [.reject(.blastRadius(11))])
        #expect(
            decide(
                "log into Edne and check the claim", "log into Aedne and check the claim",
                knowing: FixKnowledge(transcripts: Array(past.prefix(10))))
                == [.learn(heard: "edne", written: "Aedne", kind: .oneFix)])
    }

    // MARK: Shape

    @Test(
        "edits that are not one mishearing are rejected",
        arguments: [
            ("log into Edne and check the claim", "log into Edne and check the claim", .unchanged),
            (
                "log into Edne and check the claim", "log into Edne, and check the claim!",
                FixRejection.unchanged
            ),
            (
                "log into Edne and check the claim", "log into Edne now and check the claim",
                .notASubstitution
            ),
            (
                "log into Edne and check the claim", "log into and check the claim",
                .notASubstitution
            ),
            (
                "one two three four five six seven eight nine ten eleven twelve",
                "one two three four the big red dog nine ten eleven twelve", .tooManyWords
            ),
            (
                "one two three four five six seven eight nine ten eleven twelve",
                "uno two tres four cinco six siete eight nine ten eleven twelve",
                .tooManyChanges(4)
            ),
            ("log into Edne and check", "sign into Aedne and check", .tooMuchChanged(percent: 40)),
            ("its going to rain later today", "it's going to rain later today", .formattingOnly),
            ("it is going to rain later today", "it's going to rain later today", .formattingOnly),
            ("send an e mail to the team now", "send an email to the team now", .formattingOnly),
            ("send an e-mail to the team now", "send an email to the team now", .formattingOnly),
            (
                "clear the cache before you build", "clear the caches before you build",
                .formattingOnly
            ),
            ("we do not ship on fridays here", "we don't ship on fridays here", .formattingOnly),
        ] as [(String, String, FixRejection)])
    func shapeGates(heard: String, after: String, rejection: FixRejection) {
        let decisions = decide(heard, after)
        if case .tooMuchChanged = rejection {
            // Two of five words is the limit; three is past it.
            #expect(decide(heard, "sign into Aedne and check").count == 2)
            #expect(
                decide(heard, "sign onto Aedne and check") == [
                    .reject(.tooMuchChanged(percent: 60))
                ])
        } else {
            #expect(decisions == [.reject(rejection)])
        }
    }

    @Test func aSingleWordPasteNeverTeaches() {
        #expect(decide("Edne", "Aedne") == [.reject(.tooMuchChanged(percent: 100))])
    }

    @Test func eachChangeIsDecidedOnItsOwn() {
        let shaped = Self.shaped(
            "log into Edne and check the claim with Zorbo in the portal later today",
            FixKnowledge())
        let fix = ObservedFix(
            before: shaped.text,
            after: "log into Aedne and check the claim with Pleffin in the portal later today",
            shaped: shaped, takeID: Self.take, locale: Self.english, at: Self.now)
        #expect(
            FixLearner(spellChecker: FakeSpellChecker()).decide(fix, knowing: FixKnowledge())
                == [
                    FixCandidate(
                        pasted: "Edne", typed: "Aedne",
                        decision: .learn(heard: "edne", written: "Aedne", kind: .oneFix),
                        range: 9..<13, heard: "Edne"),
                    FixCandidate(
                        pasted: "Zorbo", typed: "Pleffin", decision: .reject(.soundsDifferent),
                        range: 39..<44, heard: "Zorbo"),
                ])
    }

    /// A candidate knows where its words were pasted and what was heard there: without a
    /// possessive, and not at all when a rule wrote them.
    @Test func aCandidateKnowsWhereItsWordsWerePastedAndHeard() {
        let knowledge = FixKnowledge(typed: [Replacement(spoken: "edne", written: "Aedne")])
        let shaped = Self.shaped("thanks Mark's team, log into edne today", knowledge)
        #expect(shaped.text == "thanks Mark's team, log into Aedne today")
        let fix = ObservedFix(
            before: shaped.text, after: "thanks Marc's team, log into Edne today", shaped: shaped,
            takeID: Self.take, locale: Self.english, at: Self.now)
        let candidates = FixLearner(spellChecker: FakeSpellChecker()).decide(
            fix, knowing: knowledge)
        #expect(candidates.map(\.range) == [7..<13, 29..<34])
        #expect(candidates.map(\.heard) == ["Mark", nil])
    }

    @Test func textThatIsNotWhatWasPastedIsNotJudged() {
        let shaped = Self.shaped("log into Edne and check the claim", FixKnowledge())
        let fix = ObservedFix(
            before: "something else entirely", after: "something else", shaped: shaped,
            takeID: Self.take, locale: Self.english, at: Self.now)
        #expect(
            FixLearner(spellChecker: FakeSpellChecker()).decide(fix, knowing: FixKnowledge()).map(
                \.decision) == [.reject(.provenanceMismatch)])
    }

    @Test func browserCharactersAreNormalised() {
        let shaped = Self.shaped("it's in Edne and the claim is open", FixKnowledge())
        let fix = ObservedFix(
            before: "it\u{2019}s in Edne and\u{00A0}the claim is open",
            after: "it\u{2019}s in Aedne and\u{00A0}the claim is open", shaped: shaped,
            takeID: Self.take, locale: Self.english, at: Self.now)
        #expect(
            FixLearner(spellChecker: FakeSpellChecker()).decide(fix, knowing: FixKnowledge()).map(
                \.decision) == [.learn(heard: "edne", written: "Aedne", kind: .oneFix)])
    }

    @Test func everyDecisionHasAStableCode() {
        #expect(
            FixDecision.learn(heard: "a", written: "b", kind: .oneFix).code == "learn.one-fix")
        #expect(
            FixDecision.reject(.addWrittenAsWord("Amire", because: .commonHeard)).code
                == "reject.add-written-as-word.common-heard")
        #expect(
            FixDecision.misfire(.matcher(term: "Aedne"), typed: "Edne").code == "misfire.matcher")
        #expect(
            FixDecision.pending(heard: "a", written: "b", reason: .fixRatio).code
                == "pending.fix-ratio")
        #expect(
            FixDecision.pending(heard: "a", written: "b", reason: .needsRepeatedFix).code
                == "pending.needs-repeated-fix")
        #expect(
            FixDecision.learn(heard: "a", written: "b", kind: .repeatedFix).code
                == "learn.repeated-fix")
    }
}
