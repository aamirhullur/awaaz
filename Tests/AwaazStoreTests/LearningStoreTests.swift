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
            // Changing a typed rule keeps its history.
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
            let rule = Replacement(spoken: "edne", written: "Aedne")
            try store.recordPendingFix(PendingFix(heard: "Edne", written: "Aedne", takeID: UUID()))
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
            #expect(try store.vocabulary().learned == ["edne"])
            #expect(try store.vocabulary().learnedReplacements == [rule])
            #expect(try store.vocabulary().typedReplacements.isEmpty)
            // The evidence for the heard words is spent; other heard words keep theirs.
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
                        "5TRAN", heard: "5 tran", appBundleID: "com.example.chat",
                        appName: "Chat", takeID: Self.take, at: Self.day))
                try store.addWord("aevon", at: Self.day)
                // A word already there keeps its history.
                #expect(try !store.learnWord("aevon", heard: "avvon", at: Self.day))
            }
            let reopened = try TakeStore(directory: directory, custody: custody)
            #expect(
                try reopened.wordRecords() == [
                    WordRecord(
                        word: "5TRAN", origin: .learned, heard: "5 tran", createdAt: Self.day,
                        appBundleID: "com.example.chat", appName: "Chat", takeID: Self.take),
                    WordRecord(word: "aevon", origin: .typed, createdAt: Self.day),
                ])
            #expect(try reopened.vocabulary().words == ["5TRAN", "aevon"])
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
            try store.learnWord("5TRAN", heard: "5 tran", at: Self.day)
            try store.addWord("aevon")
            try store.removeLearnedWord("5TRAN", at: Self.day)
            try store.removeLearnedWord("aevon", at: Self.day)
            #expect(try store.wordRecords().isEmpty)
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "5 tran", written: "5TRAN", reason: .removed, at: Self.day)
                ])
            #expect(try store.learnHealth().removed == 1)
        }
    }

    @Test func removingEveryLearnedRuleTakesTheLearnedWordsToo() throws {
        try withStore { store in
            try store.learnWord("5TRAN", heard: "5 tran", at: Self.day)
            try store.addWord("aevon")
            try store.learnReplacement(Replacement(spoken: "versal", written: "vercel"))
            #expect(try store.removeLearnedReplacements() == 2)
            #expect(try store.vocabulary().words == ["aevon"])
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    @Test func learningNeverOverwritesATypedRuleInAnyCase() throws {
        try withStore { store in
            let typed = Replacement(spoken: "Edne", written: "Mount Edne")
            try store.setReplacement(typed)
            #expect(
                try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
                    == .keptTyped(typed))
            #expect(try store.vocabulary().replacements == [typed])
        }
    }

    @Test func learningOverALearnedRuleKeepsItForUndo() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
            #expect(
                try store.learnReplacement(Replacement(spoken: "edne", written: "AEDNE"))
                    == .replaced(previous: Replacement(spoken: "edne", written: "Aedne")))
            #expect(try store.replacementRecords().map(\.previousWritten) == ["Aedne"])
            #expect(
                try store.undoLearned(spoken: "edne")
                    == .undone(
                        Replacement(spoken: "edne", written: "AEDNE"),
                        restored: Replacement(spoken: "edne", written: "Aedne"), neverLearn: false))
            #expect(
                try store.vocabulary().replacements == [
                    Replacement(spoken: "edne", written: "Aedne")
                ])
            #expect(try store.vocabulary().learned == ["edne"])
            #expect(try store.replacementRecords().map(\.previousWritten) == [nil])
        }
    }

    @Test func undoingAReplacedRuleBringsBackItsOwnHistory() throws {
        try withStore { store in
            let other = UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID()
            try store.learnReplacement(
                Replacement(spoken: "edne", written: "Aedne"), appBundleID: "com.apple.mail",
                appName: "Mail", takeID: Self.take, at: Self.day)
            try store.recordRevert(spoken: "edne")
            try store.learnReplacement(
                Replacement(spoken: "edne", written: "AEDNE"), appBundleID: "com.tinyspeck.slack",
                appName: "Slack", takeID: other, at: Self.day.addingTimeInterval(3600))
            try store.undoLearned(spoken: "edne")
            let record = try #require(try store.replacementRecords().first)
            #expect(record.replacement == Replacement(spoken: "edne", written: "Aedne"))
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
            let rule = Replacement(spoken: "edne", written: "Aedne")
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "edne", at: Self.day)
                    == .undone(rule, restored: nil, neverLearn: false))
            #expect(try store.vocabulary().replacements.isEmpty)
            #expect(try store.neverLearnPairs().isEmpty)
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "edne", at: Self.day)
                    == .undone(rule, restored: nil, neverLearn: true))
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "edne", written: "aedne", reason: .undoneTwice, at: Self.day)
                ])
            #expect(try store.undoLearned(spoken: "edne") == .notLearned)
        }
    }

    /// Undos count by the change: one phrase undone once and another with the same change
    /// undone once is the change undone twice.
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
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.removeReplacement(spoken: "edne", neverLearn: true, at: Self.day)
            try store.removeReplacement(spoken: "sequel", neverLearn: false)
            try store.removeReplacement(spoken: "never there", neverLearn: true)
            #expect(try store.vocabulary().replacements.isEmpty)
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(heard: "edne", written: "Aedne", reason: .removed, at: Self.day)
                ])
            #expect(try store.vocabulary().neverLearn == store.neverLearnPairs())
        }
    }

    /// Its firings and reverts stay; where and from which take it was learned go, since the
    /// person typed it now.
    @Test func editingALearnedRuleMakesItTypedAndKeepsItsHistory() throws {
        try withStore { store in
            try store.learnReplacement(
                Replacement(spoken: "edne", written: "Aedne"), appBundleID: "com.tinyspeck.slack",
                appName: "Slack", takeID: Self.take, at: Self.day)
            try store.recordFirings(spoken: ["edne"], at: Self.day)
            try store.recordRevert(spoken: "edne")
            let edited = Self.day.addingTimeInterval(60)
            try store.setReplacement(Replacement(spoken: "edne", written: "Aedne Inc"), at: edited)
            let records = try store.replacementRecords()
            #expect(
                records == [
                    ReplacementRecord(
                        replacement: Replacement(spoken: "edne", written: "Aedne Inc"),
                        origin: .typed, createdAt: edited, firedCount: 1, lastFiredAt: Self.day,
                        timesReverted: 1)
                ])
            #expect(try store.vocabulary().learned.isEmpty)
        }
    }

    @Test func removingEveryLearnedRuleIsACleanSlate() throws {
        try withStore { store in
            let rule = Replacement(spoken: "edne", written: "Aedne")
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.learnReplacement(rule)
            try store.undoLearned(spoken: "edne")
            try store.learnReplacement(rule)
            try store.learnReplacement(Replacement(spoken: "post grass", written: "Postgres"))
            try store.addNeverLearn(NeverLearnPair(heard: "cash", written: "cache"))
            #expect(try store.removeLearnedReplacements() == 2)
            #expect(try store.vocabulary().replacements.map(\.spoken) == ["sequel"])
            // Nothing goes on never learn, and the earlier undo is forgotten: one more undo of
            // the same rule, learned again, does not never learn it.
            #expect(try store.neverLearnPairs().map(\.heard) == ["cash"])
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "edne")
                    == .undone(rule, restored: nil, neverLearn: false))
        }
    }

    @Test func theCleanSlateForgetsUndosOfASpellingThatWasReplaced() throws {
        try withStore { store in
            let first = Replacement(spoken: "edne", written: "Aedne")
            let second = Replacement(spoken: "edne", written: "Edne")
            try store.learnReplacement(first)
            try store.learnReplacement(second)
            // Undoing the second spelling puts the first back, so the rule removed below is
            // the first one, not the spelling that was undone.
            try store.undoLearned(spoken: "edne")
            #expect(try store.removeLearnedReplacements() == 1)
            try store.learnReplacement(second)
            #expect(
                try store.undoLearned(spoken: "edne")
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
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"), at: later)
            // The same rule again is not learned again.
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"), at: later)
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            // Only a learned rule's firings and reverts count.
            try store.recordFirings(spoken: ["edne", "sequel", "edne"], at: later)
            try store.recordRevert(spoken: "edne", at: later)
            try store.recordRevert(spoken: "sequel", at: later)
            try store.undoLearned(spoken: "post grass", at: later)
            try store.recordPutBack(at: later)
            // Removing a typed rule, or a learned one without never learn, is not counted.
            try store.removeReplacement(spoken: "sequel", neverLearn: true, at: later)
            try store.learnReplacement(Replacement(spoken: "cube cuddle", written: "kubectl"))
            try store.removeReplacement(spoken: "cube cuddle", neverLearn: false)
            try store.removeReplacement(spoken: "edne", neverLearn: true, at: later)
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
                    replacements: [Replacement(spoken: "edne", written: "Aedne")],
                    learned: ["edne"]))
            #expect(try store.vocabulary().learned == ["edne"])
            #expect(try store.learnHealth() == LearnHealth())
        }
    }

    @Test func aTypedRuleClearsItsPairFromNeverLearnAndReplacesALearnedOne() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
            try store.addNeverLearn(NeverLearnPair(heard: "Edne", written: "AEDNE"))
            try store.addNeverLearn(NeverLearnPair(heard: "post grass", written: "Postgres"))
            try store.setReplacement(Replacement(spoken: "Edne", written: "Aedne"))
            #expect(try store.neverLearnPairs().map(\.heard) == ["post grass"])
            #expect(
                try store.replacementRecords().map { [$0.replacement.spoken, $0.origin.rawValue] }
                    == [["Edne", "typed"]])
        }
    }

    @Test func neverLearnAddsUpdatesAndRemoves() throws {
        try withStore { store in
            try store.addNeverLearn(NeverLearnPair(heard: "Edne", written: "Aedne"))
            try store.addNeverLearn(
                NeverLearnPair(heard: "edne", written: "aedne", reason: .undoneTwice, at: Self.day))
            #expect(
                try store.neverLearnPairs() == [
                    NeverLearnPair(
                        heard: "edne", written: "aedne", reason: .undoneTwice, at: Self.day)
                ])
            try store.removeNeverLearn(heard: "EDNE", written: "Aedne")
            try store.removeNeverLearn(heard: "never", written: "there")
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    /// A pair taken off never learn starts over: its next single undo is one undo, not the
    /// third.
    @Test func aPairLetBackInStartsFromNoUndos() throws {
        try withStore { store in
            let rule = Replacement(spoken: "edne", written: "Aedne")
            for _ in 0..<2 {
                try store.learnReplacement(rule)
                try store.undoLearned(spoken: "edne")
            }
            #expect(try store.neverLearnPairs().count == 1)
            try store.removeNeverLearn(heard: "edne", written: "Aedne")
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "edne")
                    == .undone(rule, restored: nil, neverLearn: false))
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    /// The same for a rule the person typed over the pair and later removed.
    @Test func aTypedRuleForgetsThePairsUndos() throws {
        try withStore { store in
            let rule = Replacement(spoken: "edne", written: "Aedne")
            for _ in 0..<2 {
                try store.learnReplacement(rule)
                try store.undoLearned(spoken: "edne")
            }
            try store.setReplacement(rule)
            try store.removeReplacement(spoken: "edne")
            #expect(try store.neverLearnPairs().isEmpty)
            try store.learnReplacement(rule)
            #expect(
                try store.undoLearned(spoken: "edne")
                    == .undone(rule, restored: nil, neverLearn: false))
            #expect(try store.neverLearnPairs().isEmpty)
        }
    }

    @Test func clearingPendingFixesLeavesNone() throws {
        try withStore { store in
            for heard in ["edne", "post grass"] {
                try store.recordPendingFix(
                    PendingFix(heard: heard, written: "Aedne", takeID: UUID(), at: Self.day))
            }
            try store.clearPendingFixes()
            #expect(try store.pendingFixes().isEmpty)
        }
    }

    /// A deleted take's pending fixes hold its words, so they go with it; another take's stay.
    @Test func deletingATakeDropsItsPendingFixes() throws {
        try withStore { store in
            let take = TakeRecord(
                startedAt: Self.day, durationMs: 1, rawText: "log into edne",
                finalText: "Log into Edne.", mode: .dictate)
            try store.save(take, audioData: nil)
            let other = PendingFix(
                heard: "post grass", written: "Postgres", takeID: UUID(), at: Self.day)
            try store.recordPendingFix(
                PendingFix(heard: "edne", written: "Aedne", takeID: take.id, at: Self.day))
            try store.recordPendingFix(other)
            try store.delete(id: take.id)
            #expect(try store.pendingFixes() == [other])
        }
    }

    @Test func pendingFixesOfTakesListOnlyThoseTakes() throws {
        try withStore { store in
            let one = PendingFix(heard: "edne", written: "Aedne", takeID: UUID(), at: Self.day)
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
                heard: "Edne", written: "Aedne", takeID: UUID(), appBundleID: "com.apple.Notes",
                appName: "Notes", at: Self.day)
            let recent = PendingFix(
                heard: "edne", written: "Aedne", takeID: UUID(),
                at: Self.day.addingTimeInterval(86_400))
            let other = PendingFix(
                heard: "post grass", written: "Postgres", takeID: UUID(),
                at: Self.day.addingTimeInterval(3600))
            for fix in [recent, old, other] { try store.recordPendingFix(fix) }
            #expect(try store.pendingFixes() == [old, other, recent])
            #expect(try store.pendingFixes(heard: "EDNE") == [old, recent])
            #expect(try store.expirePendingFixes(before: Self.day.addingTimeInterval(60)) == 1)
            #expect(try store.pendingFixes() == [other, recent])
            try store.clearPendingFixes(heard: "Post  Grass")
            #expect(try store.pendingFixes() == [recent])
        }
    }

    @Test func firingsAndRevertsAreCounted() throws {
        try withStore { store in
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
            let fired = Self.day.addingTimeInterval(10)
            try store.recordFirings(spoken: ["edne", "never there"], at: Self.day)
            try store.recordFirings(spoken: ["edne"], at: fired)
            #expect(try store.recordRevert(spoken: "edne") == 1)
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
            try store.learnReplacement(Replacement(spoken: "versal", written: "vercel"))
            #expect(try store.replacementRecords().first?.feedsMatcher == true)
            _ = try store.recordRevert(spoken: "versal")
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
                takeID: take.id, kind: .learned, pasted: "Edne", typed: "Aedne", spoken: "edne",
                written: "Aedne", range: 9..<13, at: Self.day)
            let word = FixOutcome(
                takeID: take.id, kind: .addedWord, pasted: "Mark", typed: "Marc", spoken: "Mark",
                written: "Marc", range: 7..<11, at: Self.day.addingTimeInterval(1))
            let removed = FixOutcome(
                takeID: other, kind: .ruleRemoved, pasted: "Aedne", typed: "Edne",
                spoken: "edne", written: "Aedne", reverts: 2, at: Self.day)
            for outcome in [learned, word, removed] {
                try store.recordFixOutcome(outcome)
            }
            #expect(try store.fixOutcomes(takes: [take.id]) == [learned, word])
            #expect(try store.fixOutcomes(takes: [other]) == [removed])
            #expect(try store.fixOutcomes(takes: []).isEmpty)

            // Only a learned rule or an added word is said by the notice.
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
                try store.heardTranscripts() == [
                    HeardTranscript(
                        takeID: second.id, startedAt: second.startedAt, text: "um hello world"),
                    HeardTranscript(
                        takeID: first.id, startedAt: first.startedAt, text: "um hello world"),
                ])
            #expect(
                try store.heardTranscripts(since: Self.day.addingTimeInterval(1)).map(\.takeID)
                    == [second.id])
        }
    }

    @Test func mergeAddsAndCarriesNeverLearnAsDeletions() throws {
        try withStore { store in
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
            try store.learnReplacement(Replacement(spoken: "cube cuddle", written: "kubectl"))
            let file = Vocabulary(
                words: ["Awaaz"],
                replacements: [
                    Replacement(spoken: "post grass", written: "Postgres"),
                    Replacement(spoken: "Sequel", written: "Postgres SQL"),
                    Replacement(spoken: "see mux", written: "cmux"),
                ],
                snippets: [Snippet(trigger: "my email", text: "a@example.com")],
                learned: ["post grass", "Sequel"],
                neverLearn: [NeverLearnPair(heard: "Edne", written: "Aedne", at: Self.day)])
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
                    Replacement(spoken: "see mux", written: "cmux"),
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
            words: ["Awaaz"], replacements: [Replacement(spoken: "edne", written: "Aedne")],
            learned: ["edne"],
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
