import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0009 D159
@Suite struct TakeLineTests {
    private static let take = UUID()
    // ADR 0013 D250
    private static let october2 =
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 2, hour: 12))
        ?? .now
    private static let edneRule = ReplacementRecord(
        replacement: Replacement(spoken: "edne", written: "Aedne"), origin: .learned,
        createdAt: october2, appName: "Slack")

    private func lines(
        _ text: String, changes: [DictionaryChange] = [], outcomes: [FixOutcome] = [],
        records: [ReplacementRecord] = [], words: [String] = []
    ) -> [TakeLine] {
        TakeLine.lines(
            text: text, changes: changes, outcomes: outcomes, records: records, words: words)
    }

    private func outcome(
        _ kind: FixOutcome.Kind, pasted: String, typed: String, spoken: String? = nil,
        written: String? = nil, range: Range<Int>? = nil, reverts: Int = 0,
        noticed: Bool = false
    ) -> FixOutcome {
        FixOutcome(
            takeID: Self.take, kind: kind, pasted: pasted, typed: typed, spoken: spoken,
            written: written, range: range, reverts: reverts, noticed: noticed)
    }

    @Test func aWordLearnedWithNoNoticeSaysSoWithUndo() {
        let text = "I will send the Edne renewal draft by Friday."
        let learned = outcome(
            .learned, pasted: "Edne", typed: "Aedne", spoken: "edne", written: "Aedne",
            range: 16..<20)
        #expect(
            lines(text, outcomes: [learned], records: [Self.edneRule]) == [
                TakeLine(
                    id: 0,
                    text:
                        "You changed this to Aedne after it was pasted. It is in your Dictionary now.",
                    actionTitle: "Undo", action: .undoLearned(spoken: "edne"),
                    underlines: [NSRange(location: 16, length: 4)])
            ])
        var noticed = learned
        noticed.noticed = true
        #expect(lines(text, outcomes: [noticed], records: [Self.edneRule]).isEmpty)
        #expect(lines(text, outcomes: [learned]).isEmpty)
        var respelled = Self.edneRule
        respelled.replacement.written = "Aidne"
        #expect(lines(text, outcomes: [learned], records: [respelled]).isEmpty)
    }

    @Test func anEverydayHeardWordSaysTheWordWasAddedWithAlwaysWrite() {
        let text = "Thanks Mark, I will send it tonight."
        let word = outcome(
            .addedWord, pasted: "Mark", typed: "Marc", spoken: "Mark", written: "Marc",
            range: 7..<11)
        let expected = TakeLine(
            id: 0,
            text:
                "You changed this to Marc. Mark is an everyday word, so awaaz will not change it everywhere. Marc is in your Dictionary as a word.",
            actionTitle: "Always write Marc",
            action: .setReplacement(Replacement(spoken: "Mark", written: "Marc")),
            underlines: [NSRange(location: 7, length: 4)])
        #expect(lines(text, outcomes: [word], words: ["Marc"]) == [expected])
        var noticed = word
        noticed.noticed = true
        #expect(
            lines(text, outcomes: [noticed], words: ["Marc"]) == [
                TakeLine(
                    id: 0, text: "Marc is in your Dictionary as a word.",
                    actionTitle: expected.actionTitle, action: expected.action,
                    underlines: expected.underlines)
            ])
        let rule = ReplacementRecord(
            replacement: Replacement(spoken: "mark", written: "Marc"), origin: .typed)
        #expect(lines(text, outcomes: [word], records: [rule], words: ["Marc"]).isEmpty)
        #expect(lines(text, outcomes: [word]).isEmpty)
    }

    // ADR 0009 D160
    @Test func aWordAddedForADigitSaysSoWithUndo() {
        let text = "So I changed 5 trox to 5 trox"
        let word = outcome(
            .addedDigitWord, pasted: "5 trox", typed: "5TROX", spoken: "5 trox",
            written: "5TROX", range: 13..<19)
        #expect(
            lines(text, outcomes: [word], words: ["5TROX"]) == [
                TakeLine(
                    id: 0,
                    text:
                        "You changed this to 5TROX after it was pasted. 5TROX is in your Dictionary as a word.",
                    actionTitle: "Undo", action: .undoAddedWord("5TROX", heard: "5 trox"),
                    underlines: [NSRange(location: 13, length: 6)])
            ])
        var noticed = word
        noticed.noticed = true
        #expect(
            lines(text, outcomes: [noticed], words: ["5TROX"]).map(\.text) == [
                "5TROX is in your Dictionary as a word."
            ])
        #expect(lines(text, outcomes: [word]).isEmpty)
    }

    @Test func everydayWordsOnBothSidesLearnNothingAndSaySo() {
        let text = "Clear the cash before you deploy."
        let both = outcome(.everydayWords, pasted: "cash", typed: "cache", range: 10..<14)
        #expect(
            lines(text, outcomes: [both]) == [
                TakeLine(
                    id: 0,
                    text:
                        "You changed this to cache. Both are everyday words, so nothing was learned.",
                    actionTitle: nil, action: nil,
                    underlines: [NSRange(location: 10, length: 4)])
            ])
    }

    @Test func aPhraseOfEverydayWordsIsPlural() {
        let word = outcome(
            .addedWord, pasted: "a mirror", typed: "Amire", spoken: "a mirror", written: "Amire")
        let line = lines("ask a mirror", outcomes: [word], words: ["Amire"]).first
        #expect(line?.text.contains("a mirror are everyday words, so") == true)
        #expect(line?.underlines == [NSRange(location: 4, length: 8)])
    }

    @Test func eachRuleOrWordThatChangedTheTakeHasALineWithRemove() {
        let text = "The Aedne eruption is all over the news, see cvix and Postgres."
        let changes = [
            DictionaryChange(
                heard: "Edne", written: "Aedne", range: 4..<9,
                origin: .replacement(Replacement(spoken: "edne", written: "Aedne"))),
            DictionaryChange(
                heard: "see vix", written: "cvix", range: 45..<49, origin: .matcher(term: "cvix")),
            DictionaryChange(
                heard: "post grass", written: "Postgres", range: 54..<62,
                origin: .matcher(term: "Postgres")),
        ]
        let postgres = ReplacementRecord(
            replacement: Replacement(spoken: "post grass", written: "Postgres"), origin: .typed,
            createdAt: Self.october2)
        let found = lines(
            text, changes: changes, records: [Self.edneRule, postgres], words: ["cvix"])
        #expect(
            found.map(\.text) == [
                "Changed by your dictionary: Edne to Aedne, learned in Slack, 2 Oct",
                "Changed by your dictionary: see vix to cvix, a word in your Dictionary",
                "Changed by your dictionary: post grass to Postgres, added by you, 2 Oct",
            ])
        #expect(
            found.map(\.action) == [
                .removeLearned(spoken: "edne"), .removeWord("cvix"),
                .removeTyped(spoken: "post grass"),
            ])
        #expect(found.allSatisfy { $0.actionTitle == "Remove" })
        #expect(
            found.map(\.underlines) == [
                [NSRange(location: 4, length: 5)], [NSRange(location: 45, length: 4)],
                [NSRange(location: 54, length: 8)],
            ])
    }

    @Test func aRuleGoneSinceSaysSoWithNothingToRemove() {
        let change = DictionaryChange(
            heard: "Edne", written: "Aedne", range: 4..<9,
            origin: .replacement(Replacement(spoken: "edne", written: "Aedne")))
        let gone = lines("The Aedne eruption", changes: [change])
        #expect(
            gone.map(\.text) == [
                "Changed by your dictionary: Edne to Aedne, no longer in your Dictionary"
            ])
        #expect(gone.first?.action == nil)
        var respelled = Self.edneRule
        respelled.replacement.written = "Aidne"
        #expect(
            lines("The Aedne eruption", changes: [change], records: [respelled]).first?.action
                == nil)
    }

    @Test func theSameChangeTwiceIsOneLineWithBothUnderlined() {
        let rule = Replacement(spoken: "edne", written: "Aedne")
        let changes = [
            DictionaryChange(
                heard: "Edne", written: "Aedne", range: 0..<5, origin: .replacement(rule)),
            DictionaryChange(
                heard: "Edne", written: "Aedne", range: 10..<15, origin: .replacement(rule)),
        ]
        let found = lines("Aedne and Aedne", changes: changes, records: [Self.edneRule])
        #expect(found.count == 1)
        #expect(
            found.first?.underlines == [
                NSRange(location: 0, length: 5), NSRange(location: 10, length: 5),
            ])
    }

    @Test func aRuleRemovedForBeingChangedBackSaysSoWithAddItBack() {
        let text = "The Aedne eruption is all over the news."
        let removed = outcome(
            .ruleRemoved, pasted: "Aedne", typed: "Edne", spoken: "edne", written: "Aedne",
            range: 4..<9, reverts: 2)
        let change = DictionaryChange(
            heard: "Edne", written: "Aedne", range: 4..<9,
            origin: .replacement(Replacement(spoken: "edne", written: "Aedne")))
        #expect(
            lines(text, changes: [change], outcomes: [removed]) == [
                TakeLine(
                    id: 0,
                    text:
                        "You changed Aedne back in two takes, so edne to Aedne is out of your Dictionary.",
                    actionTitle: "Add it back",
                    action: .setReplacement(Replacement(spoken: "edne", written: "Aedne")),
                    underlines: [NSRange(location: 4, length: 5)])
            ])
        let added = ReplacementRecord(
            replacement: Replacement(spoken: "edne", written: "Aedne"), origin: .typed)
        #expect(lines(text, changes: [change], outcomes: [removed], records: [added]).isEmpty)
    }

    @Test func wordsMovedSinceAreFoundOnceOrNotAtAll() {
        #expect(TakeLine.place("Edne", at: 0..<4, in: "Edne") == NSRange(location: 0, length: 4))
        #expect(
            TakeLine.place("Edne", at: 0..<4, in: "So, Edne") == NSRange(location: 4, length: 4))
        #expect(TakeLine.place("Edne", at: nil, in: "Edne and Edne") == nil)
        #expect(TakeLine.place("Edne", at: 0..<4, in: "Aedne") == nil)
        #expect(TakeLine.place("Edne", at: 40..<44, in: "Edne") == NSRange(location: 0, length: 4))
    }
}
