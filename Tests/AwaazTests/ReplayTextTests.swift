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
                if reverted { _ = try store.recordRevert(spoken: "zersell") }
            }
        ) { rig in
            if !reverted {
                #expect(
                    await eventually {
                        !rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                            .isEmpty
                    })
            }
            try await speak(rig)
            let live = try #require(rig.pastes.texts.last)
            let vocabulary = try rig.store.vocabulary()
            let replayed = Replay.text(
                heard,
                rules: TextRules(
                    vocabulary: vocabulary, reach: TextRules.reach(rig.records)),
                locale: Locale(identifier: "en_US"), screen: ScreenWords())
            #expect(replayed + " " == live)
            #expect(
                live == (reverted ? "deploy it to zersel today " : "deploy it to Zercel today "))
            let before = DictionaryMatcher(
                words: vocabulary.words, replacements: vocabulary.replacements,
                holding: vocabulary.snippets.map(\.trigger)
            ).correct(heard)
            #expect(before == "deploy it to Zercel today")
        }
    }
}
