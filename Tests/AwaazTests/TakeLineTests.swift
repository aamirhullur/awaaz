import AwaazCore
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0009 D159
@Suite struct TakeLineTests {
    private static let take = UUID()
    // ADR 0013 D250
    private static let october2 =
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 2, hour: 12))
        ?? .now
    private static let etmeRule = ReplacementRecord(
        replacement: Replacement(spoken: "etme", written: "Aetme"), origin: .learned,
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
        let text = "I will send the Etme renewal draft by Friday."
        let learned = outcome(
            .learned, pasted: "Etme", typed: "Aetme", spoken: "etme", written: "Aetme",
            range: 16..<20)
        #expect(
            lines(text, outcomes: [learned], records: [Self.etmeRule]) == [
                TakeLine(
                    id: 0,
                    text:
                        "You changed this to Aetme after it was pasted. It is in your Dictionary now.",
                    actionTitle: "Undo", action: .undoLearned(spoken: "etme"),
                    underlines: [NSRange(location: 16, length: 4)])
            ])
        var noticed = learned
        noticed.noticed = true
        #expect(lines(text, outcomes: [noticed], records: [Self.etmeRule]).isEmpty)
        #expect(lines(text, outcomes: [learned]).isEmpty)
        var respelled = Self.etmeRule
        respelled.replacement.written = "Aitme"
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
            action: .edit(.setReplacement(spoken: "Mark", written: "Marc")),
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
                    actionTitle: "Undo", action: .edit(.undoAddedWord("5TROX", heard: "5 trox")),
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
            .addedWord, pasted: "a carrot", typed: "Acare", spoken: "a carrot", written: "Acare")
        let line = lines("ask a carrot", outcomes: [word], words: ["Acare"]).first
        #expect(line?.text.contains("a carrot are everyday words, so") == true)
        #expect(line?.underlines == [NSRange(location: 4, length: 8)])
    }

    @Test func eachRuleOrWordThatChangedTheTakeHasALineWithRemove() {
        let text = "The Aetme eruption is all over the news, see cvix and Postgres."
        let changes = [
            DictionaryChange(
                heard: "Etme", written: "Aetme", range: 4..<9,
                origin: .replacement(Replacement(spoken: "etme", written: "Aetme"))),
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
            text, changes: changes, records: [Self.etmeRule, postgres], words: ["cvix"])
        #expect(
            found.map(\.text) == [
                "Changed by your dictionary: Etme to Aetme, learned in Slack, 2 Oct",
                "Changed by your dictionary: see vix to cvix, a word in your Dictionary",
                "Changed by your dictionary: post grass to Postgres, added by you, 2 Oct",
            ])
        #expect(
            found.map(\.action) == [
                .edit(.removeLearned(spoken: "etme")), .edit(.removeWord("cvix")),
                .edit(.removeReplacement(spoken: "post grass")),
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
            heard: "Etme", written: "Aetme", range: 4..<9,
            origin: .replacement(Replacement(spoken: "etme", written: "Aetme")))
        let gone = lines("The Aetme eruption", changes: [change])
        #expect(
            gone.map(\.text) == [
                "Changed by your dictionary: Etme to Aetme, no longer in your Dictionary"
            ])
        #expect(gone.first?.action == nil)
        var respelled = Self.etmeRule
        respelled.replacement.written = "Aitme"
        #expect(
            lines("The Aetme eruption", changes: [change], records: [respelled]).first?.action
                == nil)
    }

    @Test func theSameChangeTwiceIsOneLineWithBothUnderlined() {
        let rule = Replacement(spoken: "etme", written: "Aetme")
        let changes = [
            DictionaryChange(
                heard: "Etme", written: "Aetme", range: 0..<5, origin: .replacement(rule)),
            DictionaryChange(
                heard: "Etme", written: "Aetme", range: 10..<15, origin: .replacement(rule)),
        ]
        let found = lines("Aetme and Aetme", changes: changes, records: [Self.etmeRule])
        #expect(found.count == 1)
        #expect(
            found.first?.underlines == [
                NSRange(location: 0, length: 5), NSRange(location: 10, length: 5),
            ])
    }

    @Test func aRuleRemovedForBeingChangedBackSaysSoWithAddItBack() {
        let text = "The Aetme eruption is all over the news."
        let removed = outcome(
            .ruleRemoved, pasted: "Aetme", typed: "Etme", spoken: "etme", written: "Aetme",
            range: 4..<9, reverts: 2)
        let change = DictionaryChange(
            heard: "Etme", written: "Aetme", range: 4..<9,
            origin: .replacement(Replacement(spoken: "etme", written: "Aetme")))
        #expect(
            lines(text, changes: [change], outcomes: [removed]) == [
                TakeLine(
                    id: 0,
                    text:
                        "You changed Aetme back in two takes, so etme to Aetme is out of your Dictionary.",
                    actionTitle: "Add it back",
                    action: .edit(.setReplacement(spoken: "etme", written: "Aetme")),
                    underlines: [NSRange(location: 4, length: 5)])
            ])
        let added = ReplacementRecord(
            replacement: Replacement(spoken: "etme", written: "Aetme"), origin: .typed)
        #expect(lines(text, changes: [change], outcomes: [removed], records: [added]).isEmpty)
    }

    @Test func wordsMovedSinceAreFoundOnceOrNotAtAll() {
        #expect(TakeLine.place("Etme", at: 0..<4, in: "Etme") == NSRange(location: 0, length: 4))
        #expect(
            TakeLine.place("Etme", at: 0..<4, in: "So, Etme") == NSRange(location: 4, length: 4))
        #expect(TakeLine.place("Etme", at: nil, in: "Etme and Etme") == nil)
        #expect(TakeLine.place("Etme", at: 0..<4, in: "Aetme") == nil)
        #expect(TakeLine.place("Etme", at: 40..<44, in: "Etme") == NSRange(location: 0, length: 4))
    }
}
