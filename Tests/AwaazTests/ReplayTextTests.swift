import AwaazCore
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import Foundation
import Testing

@testable import Awaaz

// ADR 0013 D444
extension TakeCoordinatorLearningTests {
    @Test(arguments: [false, true])
    func replayCleansAHeardSentenceAsALiveTakeDoes(reverted: Bool) async throws {
        let heard = "deploy it to zersel today"
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "zersell", written: "Zercel"), appName: "Slack")
                try store.learnReplacement(
                    Replacement(spoken: "brandel fen", written: "Brandelfen"), appName: "Slack")
                if reverted { _ = try store.recordRevert(spoken: "zersell") }
            }
        ) { rig in
            #expect(
                await eventually {
                    rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                        .map(\.spoken).contains("brandel fen")
                })
            try await speak(rig)
            let live = try #require(rig.pastes.texts.last)
            let replayed = Replay.text(
                heard, rules: try Replay.rules(in: rig.store),
                locale: Locale(identifier: "en_US"), screen: ScreenWords())
            #expect(replayed + " " == live)
            #expect(
                live == (reverted ? "deploy it to zersel today " : "deploy it to Zercel today "))
            let vocabulary = try rig.store.vocabulary()
            let before = DictionaryMatcher(
                words: vocabulary.words, replacements: vocabulary.replacements,
                holding: vocabulary.snippets.map(\.trigger)
            ).correct(heard)
            #expect(before == "deploy it to Zercel today")
        }
    }
}

// ADR 0013 D444
nonisolated struct ScreenCheckTextTests {
    static let english = Locale(identifier: "en_US")
    static let vocabulary = Vocabulary(
        words: ["Arvia"],
        replacements: [Replacement(spoken: "zersell", written: "Zercel")],
        snippets: [Snippet(trigger: "RVA", text: "Regional Vendor Audit")],
        learned: ["zersell"])

    @Test(arguments: [false, true])
    func aLearnedRuleCorrectsOnlyInReach(inReach: Bool) {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: inReach ? ["zersell"] : [])
        let heard = "deploy it to zersel today"
        let (before, after) = ScreenCheck.corrected(
            heard, screen: ScreenWords(), rules: rules, locale: Self.english)
        let expected = inReach ? "deploy it to Zercel today" : heard
        #expect(before == expected)
        #expect(after == expected)
    }

    @Test func aSnippetTriggerHoldsItsLetters() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: [])
        let (before, after) = ScreenCheck.corrected(
            "open RVA now", screen: ScreenWords(), rules: rules, locale: Self.english)
        #expect(before == "open RVA now")
        #expect(after == "open RVA now")
    }

    @Test func outsideEnglishTheHeardTextStays() {
        let rules = TextRules(vocabulary: Self.vocabulary, reach: ["zersell"])
        let heard = "deploy it to zersel today with RVA"
        let (before, after) = ScreenCheck.corrected(
            heard, screen: ScreenWords(text: "Zercel Arvia"), rules: rules,
            locale: Locale(identifier: "fr_FR"))
        #expect(before == heard)
        #expect(after == heard)
    }
}
