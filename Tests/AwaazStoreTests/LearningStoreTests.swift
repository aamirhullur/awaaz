import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

@Suite struct LearningStoreTests {
    private static let day = Date(timeIntervalSinceReferenceDate: 780_000_000)
    private static let take = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()

    private func withStore(_ body: (TakeStore) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            try body(TakeStore(directory: directory, custody: InMemoryKeyCustody()))
        }
    }

    @Test func migratesReplacementsSavedBeforeLearningAsTyped() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let path = directory.appending(path: TakeStore.databaseName).path(
                percentEncoded: false)
            do {
                let queue = try DatabaseQueue(
                    path: path, configuration: TakeStore.configuration(key: custody.loadOrCreate()))
                try Migrations.migrator.migrate(queue, upTo: "v3")
                try queue.write { db in
                    try db.execute(
                        sql: "INSERT INTO replacements (spoken, written) VALUES (?, ?)",
                        arguments: ["sequel", "SQL"])
                }
            }
            let store = try TakeStore(directory: directory, custody: custody)
            #expect(
                try store.replacementRecords() == [
                    ReplacementRecord(
                        replacement: Replacement(spoken: "sequel", written: "SQL"), origin: .typed)
                ])
            #expect(
                try store.vocabulary().replacements == [
                    Replacement(spoken: "sequel", written: "SQL")
                ])
            #expect(try store.vocabulary().learned.isEmpty)
            #expect(try store.neverLearnPairs().isEmpty)
            #expect(try store.pendingFixes().isEmpty)
        }
    }

    @Test func aTypedReplacementRecordsWhenItWasAdded() throws {
        try withStore { store in
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"), at: Self.day)
            try store.recordFirings(spoken: ["sequel"], at: Self.day)
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQLite"))
            #expect(
                try store.replacementRecords() == [
                    ReplacementRecord(
                        replacement: Replacement(spoken: "sequel", written: "SQLite"),
                        origin: .typed, createdAt: Self.day, firedCount: 1, lastFiredAt: Self.day)
                ])
        }
    }

    @Test func learningAddsALearnedRuleWithWhereItCameFrom() throws {
        try withStore { store in
            let rule = Replacement(spoken: "etme", written: "Aetme")
            try store.recordPendingFix(PendingFix(heard: "Etme", written: "Aetme", takeID: UUID()))
            try store.recordPendingFix(PendingFix(heard: "other", written: "Other", takeID: UUID()))
            #expect(
                try store.learnReplacement(
                    rule, appBundleID: "com.tinyspeck.slackmacgap", appName: "Slack",
                    takeID: Self.take, at: Self.day) == .added)
            #expect(
                try store.replacementRecords() == [
                    ReplacementRecord(
                        replacement: rule, origin: .learned, createdAt: Self.day,
                        appBundleID: "com.tinyspeck.slackmacgap", appName: "Slack",
                        takeID: Self.take)
                ])
            #expect(try store.vocabulary().learned == ["etme"])
            #expect(try store.vocabulary().learnedReplacements == [rule])
            #expect(try store.vocabulary().typedReplacements.isEmpty)
            #expect(try store.pendingFixes().map(\.heard) == ["other"])
            #expect(try store.learnReplacement(rule) == .unchanged)
        }
    }

    @Test func aWordAFixAddedKeepsWhereItCameFromAcrossAReopen() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            do {
                let store = try TakeStore(directory: directory, custody: custody)
                #expect(
                    try store.learnWord(
                        "5TROX", heard: "5 trox", appBundleID: "com.example.chat",
                        appName: "Chat", takeID: Self.take, at: Self.day))
                try store.addWord("aevon", at: Self.day)
                #expect(try !store.learnWord("aevon", heard: "avvon", at: Self.day))
            }
            let reopened = try TakeStore(directory: directory, custody: custody)
            #expect(
                try reopened.wordRecords() == [
                    WordRecord(
                        word: "5TROX", origin: .learned, heard: "5 trox", createdAt: Self.day,
                        appBundleID: "com.example.chat", appName: "Chat", takeID: Self.take),
                    WordRecord(word: "aevon", origin: .typed, createdAt: Self.day),
                ])
            #expect(try reopened.vocabulary().words == ["5TROX", "aevon"])
        }
    }

    @Test func aWordSavedBeforeWordsKeptHistoryHasNone() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let path = directory.appending(path: TakeStore.databaseName).path(
                percentEncoded: false)
            do {
                let queue = try DatabaseQueue(
                    path: path, configuration: TakeStore.configuration(key: custody.loadOrCreate()))
                try Migrations.migrator.migrate(queue, upTo: "v10")
                try queue.write { db in
                    try db.execute(
                        sql: "INSERT INTO vocabulary_words (word) VALUES (?)", arguments: ["abaz"])
                }
            }
            let store = try TakeStore(directory: directory, custody: custody)
            #expect(try store.wordRecords() == [WordRecord(word: "abaz")])
        }
    }

    @Test func removingALearnedWordNeverLearnsItsPair() throws {
        try withStore { store in
            try store.learnWord("5TROX", heard: "5 trox", at: Self.day)
            try store.addWord("aevon")
            try store.removeLearnedWord("5TROX", at: Self.day)
            try store.removeLearnedWord("aevon", at: Self.day)
            #expect(try store.wordRecords().isEmpty)
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "5 trox", written: "5TROX", reason: .removed, at: Self.day)
                ])
            #expect(try store.learnHealth().removed == 1)
        }
    }

    @Test func removingEveryLearnedRuleTakesTheLearnedWordsToo() throws {
        try withStore { store in
            try store.learnWord("5TROX", heard: "5 trox", at: Self.day)
            try store.addWord("aevon")
            try store.learnReplacement(Replacement(spoken: "zersal", written: "zercel"))
            #expect(try store.removeLearnedReplacements() == 2)
            #expect(try store.vocabulary().words == ["aevon"])
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    @Test func learningNeverOverwritesATypedRuleInAnyCase() throws {
        try withStore { store in
            let typed = Replacement(spoken: "Etme", written: "Mount Etme")
            try store.setReplacement(typed)
            #expect(
                try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
                    == .keptTyped(typed))
            #expect(try store.vocabulary().replacements == [typed])
        }
    }

    @Test func learningOverALearnedRuleKeepsItForUndo() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            #expect(
                try store.learnReplacement(Replacement(spoken: "etme", written: "AETME"))
                    == .replaced(previous: Replacement(spoken: "etme", written: "Aetme")))
            #expect(try store.replacementRecords().map(\.previousWritten) == ["Aetme"])
            #expect(
                try store.undoLearned(spoken: "etme")
                    == .undone(
                        Replacement(spoken: "etme", written: "AETME"),
                        restored: Replacement(spoken: "etme", written: "Aetme"), neverLearn: false))
            #expect(
                try store.vocabulary().replacements == [
                    Replacement(spoken: "etme", written: "Aetme")
                ])
            #expect(try store.vocabulary().learned == ["etme"])
            #expect(try store.replacementRecords().map(\.previousWritten) == [nil])
        }
    }

    @Test func undoingAReplacedRuleBringsBackItsOwnHistory() throws {
        try withStore { store in
            let other = UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID()
            try store.learnReplacement(
                Replacement(spoken: "etme", written: "Aetme"), appBundleID: "com.apple.mail",
                appName: "Mail", takeID: Self.take, at: Self.day)
            try store.recordRevert(spoken: "etme")
            try store.learnReplacement(
                Replacement(spoken: "etme", written: "AETME"), appBundleID: "com.tinyspeck.slack",
                appName: "Slack", takeID: other, at: Self.day.addingTimeInterval(3600))
            try store.undoLearned(spoken: "etme")
            let record = try #require(try store.replacementRecords().first)
            #expect(record.replacement == Replacement(spoken: "etme", written: "Aetme"))
            #expect(record.createdAt == Self.day)
            #expect(record.appBundleID == "com.apple.mail")
            #expect(record.appName == "Mail")
            #expect(record.takeID == Self.take)
            #expect(record.timesReverted == 1)
            #expect(!record.feedsMatcher)
        }
    }

    @Test func undoRemovesALearnedRuleAndTheSecondUndoNeverLearnsIt() throws {
        try withStore { store in
            let rule = Replacement(spoken: "etme", written: "Aetme")
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "etme", at: Self.day)
                    == .undone(rule, restored: nil, neverLearn: false))
            #expect(try store.vocabulary().replacements.isEmpty)
            #expect(try store.neverLearnPairs().isEmpty)
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "etme", at: Self.day)
                    == .undone(rule, restored: nil, neverLearn: true))
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "etme", written: "aetme", reason: .undoneTwice, at: Self.day)
                ])
            #expect(try store.undoLearned(spoken: "etme") == .notLearned)
        }
    }

    // ADR 0009 D105
    @Test func theSameChangeUndoneInTwoPhrasesIsNeverLearned() throws {
        try withStore { store in
            let squash = Replacement(spoken: "squash march", written: "squash merge")
            let please = Replacement(spoken: "please march", written: "please merge")
            try store.learnReplacement(squash)
            #expect(
                try store.undoLearned(spoken: "squash march", at: Self.day)
                    == .undone(squash, restored: nil, neverLearn: false))
            try store.learnReplacement(please)
            #expect(
                try store.undoLearned(spoken: "please march", at: Self.day)
                    == .undone(please, restored: nil, neverLearn: true))
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "please march", written: "please merge", reason: .undoneTwice,
                        at: Self.day)
                ])
        }
    }

    @Test func undoNeverTouchesATypedRule() throws {
        try withStore { store in
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            #expect(try store.undoLearned(spoken: "sequel") == .notLearned)
            #expect(try store.vocabulary().replacements.count == 1)
        }
    }

    @Test func removeCanAddThePairToNeverLearn() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.removeReplacement(spoken: "etme", neverLearn: true, at: Self.day)
            try store.removeReplacement(spoken: "sequel", neverLearn: false)
            try store.removeReplacement(spoken: "never there", neverLearn: true)
            #expect(try store.vocabulary().replacements.isEmpty)
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(heard: "etme", written: "Aetme", reason: .removed, at: Self.day)
                ])
            #expect(try store.vocabulary().neverLearn == store.neverLearnPairs())
        }
    }

    // ADR 0009 D106
    @Test func editingALearnedRuleMakesItTypedAndKeepsItsHistory() throws {
        try withStore { store in
            try store.learnReplacement(
                Replacement(spoken: "etme", written: "Aetme"), appBundleID: "com.tinyspeck.slack",
                appName: "Slack", takeID: Self.take, at: Self.day)
            try store.recordFirings(spoken: ["etme"], at: Self.day)
            try store.recordRevert(spoken: "etme")
            let edited = Self.day.addingTimeInterval(60)
            try store.setReplacement(Replacement(spoken: "etme", written: "Aetme Inc"), at: edited)
            let records = try store.replacementRecords()
            #expect(
                records == [
                    ReplacementRecord(
                        replacement: Replacement(spoken: "etme", written: "Aetme Inc"),
                        origin: .typed, createdAt: edited, firedCount: 1, lastFiredAt: Self.day,
                        timesReverted: 1)
                ])
            #expect(try store.vocabulary().learned.isEmpty)
        }
    }

    @Test func removingEveryLearnedRuleIsACleanSlate() throws {
        try withStore { store in
            let rule = Replacement(spoken: "etme", written: "Aetme")
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.learnReplacement(rule)
            try store.undoLearned(spoken: "etme")
            try store.learnReplacement(rule)
            try store.learnReplacement(Replacement(spoken: "post grass", written: "Postgres"))
            try store.addNeverLearn(NeverLearnPair(heard: "cash", written: "cache"))
            #expect(try store.removeLearnedReplacements() == 2)
            #expect(try store.vocabulary().replacements.map(\.spoken) == ["sequel"])
            // ADR 0009 D107
            #expect(try store.neverLearnPairs().map(\.heard) == ["cash"])
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "etme")
                    == .undone(rule, restored: nil, neverLearn: false))
        }
    }

    @Test func theCleanSlateForgetsUndosOfASpellingThatWasReplaced() throws {
        try withStore { store in
            let first = Replacement(spoken: "etme", written: "Aetme")
            let second = Replacement(spoken: "etme", written: "Etme")
            try store.learnReplacement(first)
            try store.learnReplacement(second)
            try store.undoLearned(spoken: "etme")
            #expect(try store.removeLearnedReplacements() == 1)
            try store.learnReplacement(second)
            #expect(
                try store.undoLearned(spoken: "etme")
                    == .undone(second, restored: nil, neverLearn: false))
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    @Test func theHealthLineCountsWhatLearningDid() throws {
        try withStore { store in
            #expect(try store.learnHealth() == LearnHealth())
            let later = Self.day.addingTimeInterval(60)
            try store.learnReplacement(
                Replacement(spoken: "post grass", written: "Postgres"), at: Self.day)
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"), at: later)
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"), at: later)
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.recordFirings(spoken: ["etme", "sequel", "etme"], at: later)
            try store.recordRevert(spoken: "etme", at: later)
            try store.recordRevert(spoken: "sequel", at: later)
            try store.undoLearned(spoken: "post grass", at: later)
            try store.recordPutBack(at: later)
            try store.removeReplacement(spoken: "sequel", neverLearn: true, at: later)
            try store.learnReplacement(Replacement(spoken: "cube cuddle", written: "kubectl"))
            try store.removeReplacement(spoken: "cube cuddle", neverLearn: false)
            try store.removeReplacement(spoken: "etme", neverLearn: true, at: later)
            #expect(
                try store.learnHealth()
                    == LearnHealth(
                        learned: 3, undone: 1, removed: 1, putBack: 1, fired: 2, reverted: 1,
                        since: Self.day))
        }
    }

    @Test func anImportIsNotCountedAsLearning() throws {
        try withStore { store in
            try store.merge(
                Vocabulary(
                    replacements: [Replacement(spoken: "etme", written: "Aetme")],
                    learned: ["etme"]))
            #expect(try store.vocabulary().learned == ["etme"])
            #expect(try store.learnHealth() == LearnHealth())
        }
    }

    @Test func aTypedRuleClearsItsPairFromNeverLearnAndReplacesALearnedOne() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            try store.addNeverLearn(NeverLearnPair(heard: "Etme", written: "AETME"))
            try store.addNeverLearn(NeverLearnPair(heard: "post grass", written: "Postgres"))
            try store.setReplacement(Replacement(spoken: "Etme", written: "Aetme"))
            #expect(try store.neverLearnPairs().map(\.heard) == ["post grass"])
            #expect(
                try store.replacementRecords().map { [$0.replacement.spoken, $0.origin.rawValue] }
                    == [["Etme", "typed"]])
        }
    }

    @Test func neverLearnAddsUpdatesAndRemoves() throws {
        try withStore { store in
            try store.addNeverLearn(NeverLearnPair(heard: "Etme", written: "Aetme"))
            try store.addNeverLearn(
                NeverLearnPair(heard: "etme", written: "aetme", reason: .undoneTwice, at: Self.day))
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "etme", written: "aetme", reason: .undoneTwice, at: Self.day)
                ])
            try store.removeNeverLearn(heard: "ETME", written: "Aetme")
            try store.removeNeverLearn(heard: "never", written: "there")
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    // ADR 0009 D108
    @Test func aPairLetBackInStartsFromNoUndos() throws {
        try withStore { store in
            let rule = Replacement(spoken: "etme", written: "Aetme")
            for _ in 0..<2 {
                try store.learnReplacement(rule)
                try store.undoLearned(spoken: "etme")
            }
            #expect(try store.neverLearnPairs().count == 1)
            try store.removeNeverLearn(heard: "etme", written: "Aetme")
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "etme")
                    == .undone(rule, restored: nil, neverLearn: false))
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    @Test func aTypedRuleForgetsThePairsUndos() throws {
        try withStore { store in
            let rule = Replacement(spoken: "etme", written: "Aetme")
            for _ in 0..<2 {
                try store.learnReplacement(rule)
                try store.undoLearned(spoken: "etme")
            }
            try store.setReplacement(rule)
            try store.removeReplacement(spoken: "etme")
            #expect(try store.neverLearnPairs().isEmpty)
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "etme")
                    == .undone(rule, restored: nil, neverLearn: false))
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    @Test func clearingPendingFixesLeavesNone() throws {
        try withStore { store in
            for heard in ["etme", "post grass"] {
                try store.recordPendingFix(
                    PendingFix(heard: heard, written: "Aetme", takeID: UUID(), at: Self.day))
            }
            try store.clearPendingFixes()
            #expect(try store.pendingFixes().isEmpty)
        }
    }

    // ADR 0009 D109
    @Test func deletingATakeDropsItsPendingFixes() throws {
        try withStore { store in
            let take = TakeRecord(
                startedAt: Self.day, durationMs: 1, rawText: "log into etme",
                finalText: "Log into Etme.", mode: .dictate)
            try store.save(take, audioData: nil)
            let other = PendingFix(
                heard: "post grass", written: "Postgres", takeID: UUID(), at: Self.day)
            try store.recordPendingFix(
                PendingFix(heard: "etme", written: "Aetme", takeID: take.id, at: Self.day))
            try store.recordPendingFix(other)
            try store.delete(id: take.id)
            #expect(try store.pendingFixes() == [other])
        }
    }

    @Test func pendingFixesOfTakesListOnlyThoseTakes() throws {
        try withStore { store in
            let one = PendingFix(heard: "etme", written: "Aetme", takeID: UUID(), at: Self.day)
            let two = PendingFix(heard: "jira", written: "Jira", takeID: UUID(), at: Self.day)
            let other = PendingFix(
                heard: "post grass", written: "Postgres", takeID: UUID(), at: Self.day)
            for fix in [one, two, other] { try store.recordPendingFix(fix) }
            #expect(try store.pendingFixes(takes: [one.takeID, two.takeID]) == [one, two])
            #expect(try store.pendingFixes(takes: []).isEmpty)
        }
    }

    @Test func pendingFixesRecordListAndExpire() throws {
        try withStore { store in
            let old = PendingFix(
                heard: "Etme", written: "Aetme", takeID: UUID(), appBundleID: "com.apple.Notes",
                appName: "Notes", at: Self.day)
            let recent = PendingFix(
                heard: "etme", written: "Aetme", takeID: UUID(),
                at: Self.day.addingTimeInterval(86_400))
            let other = PendingFix(
                heard: "post grass", written: "Postgres", takeID: UUID(),
                at: Self.day.addingTimeInterval(3600))
            for fix in [recent, old, other] { try store.recordPendingFix(fix) }
            #expect(try store.pendingFixes() == [old, other, recent])
            #expect(try store.pendingFixes(heard: "ETME") == [old, recent])
            #expect(try store.expirePendingFixes(before: Self.day.addingTimeInterval(60)) == 1)
            #expect(try store.pendingFixes() == [other, recent])
            try store.clearPendingFixes(heard: "Post  Grass")
            #expect(try store.pendingFixes() == [recent])
        }
    }

    @Test func firingsAndRevertsAreCounted() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            let fired = Self.day.addingTimeInterval(10)
            try store.recordFirings(spoken: ["etme", "never there"], at: Self.day)
            try store.recordFirings(spoken: ["etme"], at: fired)
            #expect(try store.recordRevert(spoken: "etme") == 1)
            #expect(try store.recordRevert(spoken: "never there") == 0)
            let record = try #require(try store.replacementRecords().first)
            #expect(record.firedCount == 2)
            #expect(record.lastFiredAt == fired)
            #expect(record.timesReverted == 1)
            #expect(!record.feedsMatcher)
        }
    }

    @Test func aLearnedRuleFeedsTheMatcherUntilItIsChangedBack() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "zersal", written: "zercel"))
            #expect(try store.replacementRecords().first?.feedsMatcher == true)
            _ = try store.recordRevert(spoken: "zersal")
            #expect(try store.replacementRecords().first?.feedsMatcher == false)
        }
    }

    @Test func fixOutcomesAreKeptByTakeAndGoWithIt() throws {
        try withStore { store in
            let take = TakeRecord(
                startedAt: Self.day, durationMs: 1, rawText: "thanks mark",
                finalText: "Thanks Mark",
                mode: .dictate)
            try store.save(take, audio: nil)
            let other = UUID()
            let learned = FixOutcome(
                takeID: take.id, kind: .learned, pasted: "Etme", typed: "Aetme", spoken: "etme",
                written: "Aetme", range: 9..<13, at: Self.day)
            let word = FixOutcome(
                takeID: take.id, kind: .addedWord, pasted: "Mark", typed: "Marc", spoken: "Mark",
                written: "Marc", range: 7..<11, at: Self.day.addingTimeInterval(1))
            let removed = FixOutcome(
                takeID: other, kind: .ruleRemoved, pasted: "Aetme", typed: "Etme",
                spoken: "etme", written: "Aetme", reverts: 2, at: Self.day)
            for outcome in [learned, word, removed] {
                try store.recordFixOutcome(outcome)
            }
            #expect(try store.fixOutcomes(takes: [take.id]) == [learned, word])
            #expect(try store.fixOutcomes(takes: [other]) == [removed])
            #expect(try store.fixOutcomes(takes: []).isEmpty)

            try store.setFixOutcomesNoticed(true, takes: [take.id, other])
            #expect(try store.fixOutcomes(takes: [take.id]).map(\.noticed) == [true, true])
            #expect(try store.fixOutcomes(takes: [other]).map(\.noticed) == [false])
            try store.setFixOutcomesNoticed(false, takes: [take.id])
            #expect(try store.fixOutcomes(takes: [take.id]).map(\.noticed) == [false, false])

            try store.delete(id: take.id)
            #expect(try store.fixOutcomes(takes: [take.id]).isEmpty)
            #expect(try store.fixOutcomes(takes: [other]) == [removed])
        }
    }

    @Test func aTypedRuleAlwaysFeedsTheMatcher() {
        let typed = ReplacementRecord(
            replacement: Replacement(spoken: "a", written: "b"), origin: .typed)
        #expect(typed.feedsMatcher)
    }

    @Test func heardTranscriptsAreTheRawTextNewestFirst() throws {
        try withStore { store in
            let first = TakeStoreTests.record(startedAt: Self.day)
            let second = TakeStoreTests.record(startedAt: Self.day.addingTimeInterval(60))
            try store.save(first, audio: nil)
            try store.save(second, audio: nil)
            #expect(
                try store.heardTranscripts(holding: []) == [
                    HeardTranscript(
                        takeID: second.id, startedAt: second.startedAt, text: "um hello world"),
                    HeardTranscript(
                        takeID: first.id, startedAt: first.startedAt, text: "um hello world"),
                ])
            #expect(
                try store.heardTranscripts(
                    holding: [], since: Self.day.addingTimeInterval(1)
                ).map(\.takeID)
                    == [second.id])
        }
    }

    // ADR 0009 D203
    @Test func heardTranscriptsHoldEveryPieceAsItIsWritten() throws {
        try withStore { store in
            let texts = [
                "ask Etme about 100% of it", "ask etme about 1000 of it", "ETME ask",
                "ask about it", "a_b", "acb", "a\\b", "note\0 etme",
            ]
            for (index, text) in texts.enumerated() {
                var take = TakeStoreTests.record(
                    startedAt: Self.day.addingTimeInterval(-Double(index)))
                take.rawText = text
                try store.save(take, audio: nil)
            }
            func held(_ pieces: String...) throws -> [String] {
                try store.heardTranscripts(holding: pieces).map(\.text)
            }
            #expect(try held("etme") == Array(texts.prefix(3)))
            #expect(try held("ask", "etme") == Array(texts.prefix(3)))
            #expect(try held("etme", "about") == Array(texts.prefix(2)))
            #expect(try held("100%") == [texts[0]])
            #expect(try held("a_b") == ["a_b"])
            #expect(try held("a\\b") == ["a\\b"])
            #expect(try held("nowhere").isEmpty)
            #expect(try held("note") == ["note"])
        }
    }

    @Test func mergeAddsAndCarriesNeverLearnAsDeletions() throws {
        try withStore { store in
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            try store.learnReplacement(Replacement(spoken: "cube cuddle", written: "kubectl"))
            let file = Vocabulary(
                words: ["Awaaz"],
                replacements: [
                    Replacement(spoken: "post grass", written: "Postgres"),
                    Replacement(spoken: "Sequel", written: "Postgres SQL"),
                    Replacement(spoken: "see vix", written: "cvix"),
                ],
                snippets: [Snippet(trigger: "my email", text: "a@example.com")],
                learned: ["post grass", "Sequel"],
                neverLearn: [NeverLearnPair(heard: "Etme", written: "Aetme", at: Self.day)])
            let merge = try store.merge(file)
            #expect(
                merge
                    == VocabularyMerge(
                        words: 1, replacements: 2, snippets: 1, neverLearn: 1, removed: 1))
            let vocabulary = try store.vocabulary()
            #expect(vocabulary.words == ["Awaaz"])
            #expect(
                vocabulary.replacements == [
                    Replacement(spoken: "cube cuddle", written: "kubectl"),
                    Replacement(spoken: "post grass", written: "Postgres"),
                    Replacement(spoken: "see vix", written: "cvix"),
                    Replacement(spoken: "sequel", written: "SQL"),
                ])
            #expect(vocabulary.learned == ["cube cuddle", "post grass"])
            #expect(vocabulary.snippets == [Snippet(trigger: "my email", text: "a@example.com")])
            #expect(vocabulary.neverLearn == file.neverLearn)
        }
    }

    @Test func aFileFromBeforeLearningStillDecodes() throws {
        let json = """
            {"replacements":[{"spoken":"sequel","written":"SQL"}],"snippets":[],"words":["Awaaz"]}
            """
        let vocabulary = try JSONDecoder().decode(Vocabulary.self, from: Data(json.utf8))
        #expect(
            vocabulary
                == Vocabulary(
                    words: ["Awaaz"], replacements: [Replacement(spoken: "sequel", written: "SQL")])
        )
    }

    @Test func aVocabularyRoundTripsThroughJSON() throws {
        let vocabulary = Vocabulary(
            words: ["Awaaz"], replacements: [Replacement(spoken: "etme", written: "Aetme")],
            learned: ["etme"],
            neverLearn: [
                NeverLearnPair(heard: "cash", written: "cache", reason: .undoneTwice, at: Self.day)
            ])
        let data = try JSONEncoder().encode(vocabulary)
        #expect(try JSONDecoder().decode(Vocabulary.self, from: data) == vocabulary)
        let unknownReason = """
            {"heard":"a","written":"b","reason":"something newer"}
            """
        #expect(
            try JSONDecoder().decode(NeverLearnPair.self, from: Data(unknownReason.utf8))
                == NeverLearnPair(heard: "a", written: "b"))
    }
}
