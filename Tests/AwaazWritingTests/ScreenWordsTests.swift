import Testing

@testable import AwaazWriting

@Suite struct ScreenWordsTests {

    @Test func uncommonWordsCountWhereverTheyStand() {
        let screen = ScreenWords(text: "Dresk\nopen the mobbin page for the aevon repo")
        #expect(Set(screen.names) == ["Dresk", "mobbin", "aevon"])
    }

    @Test func aCommonWordCountsOnlyCapitalisedInsideASentence() {
        let screen = ScreenWords(
            text: "I asked Claude to fix it.\nClaude Code is open, so ask Claude")
        #expect(screen.names == ["Claude"])
    }

    @Test func labelsAtTheStartOfALineNeverCount() {
        let screen = ScreenWords(text: "Settings\nArchive\nSend\nNew Thread")
        #expect(screen.isEmpty)
    }

    @Test func aCommonWordAlsoWrittenInLowercaseIsAWordNotAName() {
        let screen = ScreenWords(text: "ask Mark about it, then mark this done")
        #expect(screen.isEmpty)
    }

    @Test func aCapitalAfterAFullStopSaysNothing() {
        let screen = ScreenWords(text: "it broke. Cloud builds were slow")
        #expect(screen.isEmpty)
    }

    @Test func capitalsShortWordsAndTitlesDoNotCount() {
        let screen = ScreenWords(text: "see the README and the API in T3 now")
        #expect(screen.isEmpty)
        #expect(ScreenWords(text: "open Claude Code here, ask Claude").names == ["Claude"])
    }

    @Test func possessivesCountAsTheName() {
        let screen = ScreenWords(text: "that was Claude's idea, ask Claude")
        #expect(screen.names == ["Claude"])
    }

    @Test func theMostFrequentAreKept() {
        let text = (0..<(ScreenWords.mostWords + 50)).map {
            "zork\(String(repeating: "q", count: $0 % 40))x"
        }
        .joined(separator: " ")
        #expect(ScreenWords(text: text).names.count <= ScreenWords.mostWords)
    }

    private func corrected(
        _ heard: String, screen: String, words: [String] = []
    ) -> String {
        DictionaryMatcher(words: words, replacements: [], screen: ScreenWords(text: screen))
            .correct(heard)
    }

    @Test func aCommonHeardWordBecomesTheNameOnScreen() {
        let chat = "I asked Claude to look at the logs and then Claude found it"
        #expect(
            corrected("I can see it in cloud code on terminal", screen: chat)
                == "I can see it in Claude code on terminal")
        #expect(corrected("open clawed code", screen: chat) == "open Claude code")
    }

    @Test func withoutTheScreenNothingChanges() {
        #expect(DictionaryMatcher(words: []).correct("in cloud code") == "in cloud code")
        #expect(corrected("in cloud code", screen: "") == "in cloud code")
    }

    @Test func aThreadQuotingTheSoundAlikeStillGetsTheName() {
        let thread =
            "it kept cloud code. it wrote cloud again, so cloud stays. then ask Claude, tell Claude"
            + " and open Claude Code"
        #expect(corrected("open cloud code", screen: thread) == "open Claude code")
    }

    @Test func anUncommonHeardWordTheScreenAlsoShowsStays() {
        let screen = "the dresc tool and the dresc tool beside the Dresk bot"
        #expect(corrected("use dresc now", screen: screen) == "use dresc now")
    }

    @Test func aNearMissOfAnUncommonScreenWordIsFixed() {
        let screen = "Like the Dresk bot or Tamsel notes"
        #expect(corrected("similar to the dresc bot", screen: screen) == "similar to the Dresk bot")
    }

    @Test func aPossessiveNearMissKeepsItsEnding() {
        let screen = "Like the Dresk bot or Tamsel notes"
        #expect(corrected("open dresc's reply", screen: screen) == "open Dresk's reply")
    }

    @Test(
        "a contraction stays though a name on screen sounds like it",
        arguments: [
            ("Let's message her", "ask Letts about it, then ping Letts"),
            ("I don't know yet", "ask Dundee about it, then ping Dundee"),
            ("we'll see tomorrow", "ask Weil about it, then ping Weil"),
            ("what's up", "ask Watt about it, then ping Watt"),
            ("where's the doc", "ask Ware about it, then ping Ware"),
            ("you're right", "ask Yure about it"),
            ("we're done", "ask Wehr about it, then ping Wehr"),
        ])
    func aContractionStays(heard: String, screen: String) {
        #expect(corrected(heard, screen: screen) == heard)
    }

    // ADR 0008 D156
    @Test(
        "an everyday word on screen replaces nothing the person said",
        arguments: [
            (
                "What time is it? I know what they want",
                "a task named Wait for it, then Wait for me"
            ),
            ("She asked \"What time is it?\"", "a task named Wait for it, then Wait for me"),
            ("it will whet your appetite", "a task named Wait for it, then Wait for me"),
            ("slow down a bit", "click it and then Done shows, so pause until Done appears"),
            ("send it over", "it says Sent there, then Sent again"),
            ("a lot of stuff to do", "a badge that says Staff, beside another Staff badge"),
            ("make it smaller", "I asked Mike about it, then Mike left"),
            ("I told Luke about it", "it says Like there, then Like again"),
            ("I told Maeve about it", "press Move here, then press Move there"),
        ])
    func anEverydayWordOnScreenIsNoName(heard: String, screen: String) {
        #expect(ScreenWords(text: screen).names.isEmpty)
        #expect(corrected(heard, screen: screen) == heard)
    }

    // ADR 0008 D156
    @Test func anEverydayNameInTheDictionaryOrGivenStillFixesAWord() {
        let screen = "ask Stephen about it, then ping Stephen"
        let heard = "I told Steven he can do it"
        #expect(corrected(heard, screen: screen) == heard)
        #expect(
            corrected(heard, screen: screen, words: ["Stephen"]) == "I told Stephen he can do it")
        let given = ScreenWords(known: ["Stephen Okonji"], adding: ScreenWords(text: screen))
        #expect(given.names == ["Stephen", "Okonji"])
        #expect(
            DictionaryMatcher(words: [], screen: given).correct(heard)
                == "I told Stephen he can do it")
    }

    // ADR 0008 D156
    @Test func aGuestWithAnEverydayNameLeavesOrdinaryWords() {
        let screen = ScreenWords(
            known: ["Mike Okonji", "Will Okonji"],
            adding: ScreenWords(text: "ask Mike and tell Mike, then ask Will and tell Will"))
        #expect(screen.names == ["Mike", "Okonji", "Will"])
        let heard = "Well, make it smaller. Make it well"
        #expect(DictionaryMatcher(words: [], screen: screen).correct(heard) == heard)
    }

    // ADR 0008 D157
    @Test(
        "a label never replaces an everyday word",
        arguments: [
            ("What is on for today", "Todo\nIn Progress\nDone"),
            ("I have a lot to do, so what is left to do?", "Todo\nIn Progress\nDone"),
            ("it is quite good", "Queued\nIn progress\nSuccess"),
        ])
    func aLabelLeavesAnEverydayWord(heard: String, screen: String) {
        #expect(!ScreenWords(text: screen).isEmpty)
        #expect(corrected(heard, screen: screen) == heard)
    }

    // ADR 0008 D157
    @Test func aLabelStillFixesAWordThatIsNotEveryday() {
        #expect(corrected("ask vilsar today", screen: "Velsar\nOkonji") == "ask Velsar today")
        #expect(corrected("open the dres kit", screen: "Dreskit\nHome") == "open the Dreskit")
        #expect(
            corrected("put it in good step", screen: "GoodStep\nHome") == "put it in GoodStep",
            "a capital inside a word marks a name, a label or not")
    }

    // ADR 0008 D158
    @Test func aGuestsNameLeavesTheSmallWordsThatSpellIt() {
        let screen = ScreenWords(
            known: ["Tobe Okonji"], adding: ScreenWords(text: "ask Tobe, then ping Tobe"))
        let matcher = DictionaryMatcher(words: [], screen: screen)
        #expect(matcher.correct("it has to be today") == "it has to be today")
        #expect(matcher.correct("I told tobe today") == "I told Tobe today")
    }

    @Test func aWordThatSoundsDifferentStays() {
        let screen = "I asked Claude to fix it, then Claude did"
        #expect(corrected("the crowd was loud", screen: screen) == "the crowd was loud")
    }

    @Test func theDictionarySpellingWinsOverTheScreens() {
        let matcher = DictionaryMatcher(
            words: ["aevon"], replacements: [], screen: ScreenWords(text: "the Aevon repo"))
        #expect(matcher.screenTerms.isEmpty)
    }

    @Test func aNameSeenOnceIsNotEnough() {
        #expect(ScreenWords(text: "you have mail Done").isEmpty)
        #expect(corrected("in cloud code", screen: "I asked Claude") == "in cloud code")
    }

    @Test func aCommonWordIsNeverOnlyRecased() {
        let screen = "run it with Jest here, then with Jest again"
        #expect(ScreenWords(text: screen).names == ["Jest"])
        #expect(corrected("it was a jest", screen: screen) == "it was a jest")
    }

    @Test func aDictionaryWordOnScreenReachesTheHeardWordToo() {
        let screen = "open the aevon repo"
        #expect(
            corrected("check evan files", screen: screen, words: ["aevon"])
                == "check aevon files")
        #expect(
            corrected("check evan files", screen: "", words: ["aevon"]) == "check evan files")
    }

    @Test func aMishearingPastedBeforeDoesNotBlockTheName() {
        let thread = "open cloud code. I asked Claude, then Claude and Claude fixed it"
        #expect(corrected("in cloud code", screen: thread) == "in Claude code")
    }

    @Test func aNameWithCapitalsInsideIsNoNameForACommonWord() {
        let screen = "add it to the TODOs list, all TODOs done"
        #expect(corrected("for today's list", screen: screen) == "for today's list")
    }

    @Test func aWordWithOtherBeatsStays() {
        let screen = "use Sonnet for this, then Sonnet again"
        #expect(
            corrected("I sent it and it can sound odd once signed", screen: screen)
                == "I sent it and it can sound odd once signed")
    }

    @Test(
        "syllables",
        arguments: [
            ("cloud", 1), ("claude", 1), ("clawed", 1), ("sonnet", 2), ("sent", 1),
            ("signed", 1), ("evan", 2), ("aevon", 2), ("dresk", 1), ("omar", 2),
        ])
    func syllables(word: String, count: Int) {
        #expect(DictionaryMatcher.syllables(word) == count)
    }

    @Test func aCommonWordWithAnEndingIsNoName() {
        #expect(ScreenWords(text: "it merges and rebuilds the verdicts").isEmpty)
    }

    @Test func aWordNeverGainsOrLosesAnEnding() {
        #expect(
            corrected("open the zorbo now", screen: "the zorbos are here") == "open the zorbo now")
    }

    @Test func aNameTypedInLowercaseNowAndThenStillCounts() {
        let thread =
            "I corrected cloud to claude so many times. can you ask Claude, then open Claude Code"
            + " and ask Claude again"
        #expect(ScreenWords(text: thread).names.contains("Claude"))
        #expect(corrected("then open cloud code", screen: thread) == "then open Claude code")
    }

    @Test func aWordWrittenBothWaysAboutAsOftenIsNoName() {
        let screen = "open Stack, see Stack, then stack this and stack that"
        #expect(ScreenWords(text: screen).isEmpty)
    }

    @Test func aNameKeepsTheSpellingItHasAsAName() {
        let screen = "the dresk bot pasted, so ask the Dresk bot again"
        #expect(ScreenWords(text: screen).names == ["Dresk"])
    }

    @Test func aCommonWordAfterAnotherNameStays() {
        let chat = "can you ask Claude, then open Claude Code and ask Claude again"
        let heard =
            "I have my backups stored in Railways Cloud and use them. Google's Cloud has been"
            + " unreliable, so use Google Cloud less"
        #expect(corrected(heard, screen: chat) == heard)
        #expect(corrected("so open Cloud Code now", screen: chat) == "so open Claude Code now")
        #expect(corrected("I cloud it", screen: chat) == "I Claude it")
    }

    // ADR 0017 D25
    @Test func knownNamesCountWhereverTheyStandAheadOfTheScreens() {
        let screen = ScreenWords(
            known: ["Velsar Okonji", "Okonji's team"], adding: ScreenWords(text: "Dresk\nOkonji"))
        #expect(screen.names == ["Velsar", "Okonji", "Dresk"])
        #expect(screen.known == ["Velsar", "Okonji", "team"])
        #expect(ScreenWords(known: [], adding: ScreenWords()) == ScreenWords())
        #expect(ScreenWords(known: ["2026", "Q3"]).names == ["Q3"])
    }

    // ADR 0017 D25
    @Test func aCommonWordGivenAsANameIsLeftOutOfTheReachButKnown() {
        let screen = ScreenWords(known: ["Will Okonji", "Daily standup"])
        #expect(screen.names == ["Okonji", "standup"])
        #expect(screen.known == ["Will", "Okonji", "Daily", "standup"], "the roster keeps them")
        let matcher = DictionaryMatcher(
            words: [], replacements: [], screen: ScreenWords(known: ["Will", "Okonji"]))
        #expect(matcher.correct("well that went well") == "well that went well")
    }

    // ADR 0017 D25
    @Test func aNearMissOfAKnownNameIsFixed() {
        let matcher = DictionaryMatcher(
            words: [], replacements: [], screen: ScreenWords(known: ["Velsar", "Benkat"]))
        #expect(matcher.correct("so vilsar and binkut met") == "so Velsar and Benkat met")
    }

    // ADR 0017 D25
    @Test func aScreenWordIsPutBackAsHeardWhereKeepingSaysSo() {
        let chat = "I asked Claude to look at the logs and then Claude found it"
        let matcher = DictionaryMatcher(
            words: ["Zercel"], replacements: [], screen: ScreenWords(text: chat))
        let heard = "the cloud costs, deploy to zersel"
        #expect(matcher.correct(heard) == "the Claude costs, deploy to Zercel")
        #expect(
            matcher.correct(heard) { heard, _ in heard == "cloud" }
                == "the cloud costs, deploy to Zercel")
        #expect(
            matcher.correct(heard) { _, _ in true } == "the cloud costs, deploy to Zercel",
            "a dictionary word is never put back")
        #expect(matcher.correct(heard) { _, _ in false } == matcher.correct(heard))
    }

    // ADR 0017 D25
    @Test func everydayWordsHoldTheWordsMeetingsMustKeepAndNotRarerNames() {
        #expect(EverydayWords.contains("cloud"))
        #expect(EverydayWords.contains("well"))
        #expect(!EverydayWords.contains("karim"))
        #expect(!EverydayWords.contains("imran"))
    }

    @Test func screenTermsNameWhatCameFromTheScreen() {
        let matcher = DictionaryMatcher(
            words: ["mobbin"], replacements: [],
            screen: ScreenWords(text: "I asked Claude about mobbin, then Claude answered"))
        #expect(matcher.screenTerms == ["Claude"])
    }
}
