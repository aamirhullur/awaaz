import AwaazCore
import AwaazWriting
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0008 D141
nonisolated struct TextRulesTests {
    static let english = Locale(identifier: "en_US")
    static let vocabulary = Vocabulary(
        words: ["Quorvel", "Taliqa"],
        replacements: [
            Replacement(spoken: "zed bar", written: "Zedbar"),
            Replacement(spoken: "brin dell", written: "Brindell"),
            Replacement(spoken: "fen hollow", written: "Fenhollow"),
        ],
        snippets: [Snippet(trigger: "my sign off", text: "Warm wishes, Pell")],
        learned: ["brin dell", "fen hollow"])
    static let reach: Set<String> = ["brin dell"]
    static let screen = ScreenWords(text: "Notes from Orvanta and Quorvel planning")

    static let transcripts = [
        "send it to quorvel and taliqa",
        "ask zed bar about brin dell and fen hollow",
        "thanks for the update my sign off",
        "the orvanta notes go to quorvell today",
        "scratch that new line call RVA about the plan",
    ]

    static func oldMatcher(screen: ScreenWords, holdsSnippets: Bool) -> DictionaryMatcher {
        let learned = vocabulary.learnedReplacements.filter { reach.contains($0.spoken) }
        return DictionaryMatcher(
            words: vocabulary.words, replacements: vocabulary.typedReplacements + learned,
            holding: vocabulary.replacements.map(\.spoken)
                + (holdsSnippets ? vocabulary.snippets.map(\.trigger) : []),
            screen: screen)
    }

    static func oldTake(_ heard: String, screen: ScreenWords) -> String {
        Shaper(replacements: vocabulary.replacements, snippets: vocabulary.snippets)
            .shapedWithProvenance(
                heard, mode: .dictate, locale: Self.english,
                dictionary: oldMatcher(screen: screen, holdsSnippets: true)
            ).text
    }

    static func oldRemote(_ heard: String) -> String {
        Shaper(replacements: vocabulary.replacements, snippets: [])
            .shapedWithProvenance(
                heard, mode: .dictate, locale: Self.english,
                dictionary: oldMatcher(screen: ScreenWords(), holdsSnippets: false)
            ).text
    }

    static func oldLine(_ heard: String, screen: ScreenWords) -> String {
        var corrected = oldMatcher(screen: ScreenWords(), holdsSnippets: false).correct(heard)
        if !screen.isEmpty {
            let given = Set(screen.known.map { $0.lowercased() })
            corrected = oldMatcher(screen: screen, holdsSnippets: false).correct(heard) {
                heard, screen in
                !given.contains(screen.lowercased()) && EverydayWords.makeUp(heard)
            }
        }
        return Shaper(replacements: vocabulary.replacements, snippets: [])
            .shapedLine(corrected, dictionary: nil).text
    }

    @Test(arguments: transcripts)
    func takeCleansAsTheTakeDid(heard: String) {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        for screen in [ScreenWords(), Self.screen] {
            let cleaned = rules.take(
                heard, mode: .dictate, locale: Self.english,
                dictionary: rules.dictionary(
                    for: Self.english, screen: screen, expandsSnippets: true)
            ).text
            #expect(cleaned == Self.oldTake(heard, screen: screen))
        }
    }

    @Test(arguments: transcripts)
    func remoteCleansAsTheRemoteRequestDid(heard: String) {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        #expect(rules.remote(heard, locale: Self.english) == Self.oldRemote(heard))
    }

    @Test(arguments: transcripts)
    func meetingLineCleansAsTheLineDid(heard: String) {
        EverydayWords.load()
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        for screen in [ScreenWords(), Self.screen] {
            let dictionary = rules.lineDictionary(
                locale: Self.english, screen: screen, reusing: nil)
            #expect(
                rules.line(heard, dictionary: dictionary, meeting: UUID())
                    == Self.oldLine(heard, screen: screen))
        }
    }

    // ADR 0008 D156
    @Test func aGuestWithAnEverydayNameStillFixesALine() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        let window = ScreenWords(text: "ask Stephen about it, then ping Stephen")
        let heard = "I told Steven he can do it"
        for (screen, wanted) in [
            (window, heard),
            (ScreenWords(known: ["Stephen Okonji"], adding: window), "I told Stephen he can do it"),
        ] {
            let dictionary = rules.lineDictionary(
                locale: Self.english, screen: screen, reusing: nil)
            #expect(rules.line(heard, dictionary: dictionary, meeting: UUID()) == wanted)
        }
    }

    // ADR 0017 D25
    @Test func aWindowWordNeverReplacesARunOfEverydayWordsInALine() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        let window = ScreenWords(text: "add a Goodstep here, then open the Goodstep again")
        let heard = "that is a good step"
        #expect(
            rules.dictionary(for: Self.english, screen: window, expandsSnippets: false)?
                .correct(heard) == "that is a Goodstep")
        let dictionary = rules.lineDictionary(locale: Self.english, screen: window, reusing: nil)
        #expect(rules.line(heard, dictionary: dictionary, meeting: UUID()) == heard)
    }

    @Test func onlyATakeExpandsSnippets() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        let heard = "thanks my sign off"
        let take = rules.take(
            heard, mode: .dictate, locale: Self.english,
            dictionary: rules.dictionary(for: Self.english, expandsSnippets: true)
        ).text
        let line = rules.line(
            heard,
            dictionary: rules.lineDictionary(
                locale: Self.english, screen: ScreenWords(), reusing: nil),
            meeting: UUID())
        #expect(take.contains("Warm wishes, Pell"))
        #expect(!rules.remote(heard, locale: Self.english).contains("Warm wishes"))
        #expect(!line.contains("Warm wishes"))
    }

    @Test func learnedRulesFeedTheMatcherOnlyInReach() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        #expect(rules.replacements.map(\.spoken) == ["zed bar", "brin dell"])
        let records = [
            ReplacementRecord(
                replacement: Replacement(spoken: "brin dell", written: "Brindell"),
                origin: .learned),
            ReplacementRecord(
                replacement: Replacement(spoken: "fen hollow", written: "Fenhollow"),
                origin: .learned, timesReverted: 1),
            ReplacementRecord(
                replacement: Replacement(spoken: "zed bar", written: "Zedbar"), origin: .typed),
        ]
        #expect(TextRules.reach(records) == Self.reach)
    }

    @Test func aLineDictionaryIsReusedUntilItsInputsChange() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: Self.reach)
        let fresh = rules.lineDictionary(locale: Self.english, screen: Self.screen, reusing: nil)
        #expect(fresh.given.isEmpty)
        let built = LineDictionary(
            locale: Self.english, screen: Self.screen, vocabulary: Self.vocabulary,
            replacements: rules.replacements, given: ["kept marker"], plain: nil, withScreen: nil)
        let again = rules.lineDictionary(locale: Self.english, screen: Self.screen, reusing: built)
        #expect(again.given == ["kept marker"])
        #expect(again.plain == nil)
        let other = TextRules(vocabulary: Self.vocabulary, reach: [])
            .lineDictionary(locale: Self.english, screen: Self.screen, reusing: built)
        #expect(other.replacements.map(\.spoken) == ["zed bar"])
        #expect(other.plain != nil)
    }

    // ADR 0008 D123
    @Test func aRemoteRequestDoesNotHoldSnippetTriggers() {
        let vocabulary = Vocabulary(
            words: ["Arvia"],
            snippets: [Snippet(trigger: "RVA", text: "Regional Vendor Audit")])
        let rules = TextRules(vocabulary: vocabulary, reach: [])
        let heard = "open RVA now"
        #expect(
            rules.dictionary(for: Self.english, expandsSnippets: true)?.correct(heard)
                == "open RVA now")
        #expect(
            rules.dictionary(for: Self.english, expandsSnippets: false)?.correct(heard)
                == "open Arvia now")
        let remote = rules.remote(heard, locale: Self.english)
        #expect(remote.contains("Arvia"))
        #expect(!remote.contains("Regional"))
    }
}
