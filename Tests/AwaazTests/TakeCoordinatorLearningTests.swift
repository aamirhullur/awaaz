import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import CoreGraphics
import Foundation
import Testing

@testable import Awaaz

/// Learning from fixes through the coordinator: whole takes with a fake microphone, recognizer,
/// focus and pasteboard, and a fake field watcher whose results the tests hand over as the
/// watcher thread would, so nothing touches Accessibility.
@Suite(.serialized) struct TakeCoordinatorLearningTests {
    static let etme = "log into Etme and check the claim"
    static let aetme = "log into Aetme and check the claim"

    /// One coordinator over fakes and a fresh store, and what it pasted.
    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let store: TakeStore
        let vocabulary: VocabularyModel
        let recognizer: FakeRecognizer
        let pastes: PasteLog
        let field: FakeFieldEditor
        /// The clock the coordinator's holds and the notice queue sleep on.
        let clock: TestClock
        /// Every watcher the coordinator made, newest last.
        let watchers: () -> [FakeWatcher]

        var watcher: FakeWatcher? { watchers().last }

        /// The learned and typed rules in the store.
        var records: [ReplacementRecord] {
            (try? store.replacementRecords()) ?? []
        }

        /// The notice on screen, if one is.
        var notice: PreviewNotice? {
            preview.phase.notice
        }
    }

    /// Runs `body` with a rig whose takes hear the next of `takes`, the last repeating; `setUp`
    /// fills the store first.
    func withRig(
        takes: [String] = [etme], learn: Bool = true, fallback: Bool = false,
        setUp: (TakeStore) throws -> Void = { _ in }, _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-learning-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // A path names a suite in the temporary folder: a plain name left an empty plist in
        // ~/Library/Preferences for every test, removePersistentDomain or not.
        let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try setUp(store)
        let recognizer = FakeRecognizer(takes: takes, fallback: fallback)
        let pastes = PasteLog()
        let field = FakeFieldEditor()
        let made = MadeWatchers()
        let clock = TestClock()
        defer { clock.stop() }
        var parts = TakeCoordinator.Parts()
        parts.clock = clock
        parts.quietLanding()
        // Never the Mac's own audio: muting is on by default.
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.capture = FakeCapture()
        parts.recognizer = recognizer
        parts.focus = FakeFocus()
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.undoer = { Undoer(field: field, events: pastes, writes: $0) }
        parts.fieldEditor = field
        parts.watcher = { onResult in made.make(onResult) }
        parts.spellChecker = KnowingSpellChecker()
        parts.defaults = defaults
        parts.rawShortcutHeld = { false }
        let preview = PreviewModel(clock: clock)
        let profiles = ProfilesModel()
        let vocabulary = VocabularyModel()
        vocabulary.store = store
        let coordinator = TakeCoordinator(
            preview: preview, history: HistoryModel(profiles: profiles), vocabulary: vocabulary,
            profiles: profiles,
            settings: Settings(
                locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: learn),
            parts: parts)
        coordinator.store = store
        try await body(
            Rig(
                coordinator: coordinator, preview: preview, store: store,
                vocabulary: vocabulary, recognizer: recognizer, pastes: pastes, field: field,
                clock: clock, watchers: { made.all }))
        #expect(recognizer.violations.isEmpty)
    }

    /// The watchers a rig's coordinator made.
    final class MadeWatchers {
        private(set) var all: [FakeWatcher] = []

        func make(
            _ onResult: @escaping @MainActor @Sendable (FieldWatchResult) -> Void
        ) -> FakeWatcher {
            let watcher = FakeWatcher().attach(onResult)
            all.append(watcher)
            return watcher
        }
    }

    /// Holds the key until the recognizer has heard the whole tone, then releases it, and waits
    /// for the take to be stored and the pill to go.
    func speak(_ rig: Rig) async throws {
        let fed = rig.recognizer.fed
        let stored = try rig.store.takes(limit: 100).count
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed == fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
        await finish(rig, stored: stored + 1)
    }

    /// Waits for the released take to be the `stored`th in the store, then moves the clock
    /// through the pill's hold until it goes. The clock stays put until the take is stored, so
    /// no deadline of the take's can fire while the fakes are still at work.
    func finish(_ rig: Rig, stored: Int) async {
        #expect(await eventually { (try? rig.store.takes(limit: 100).count) == stored })
        #expect(await rig.clock.run { rig.preview.phase == .idle })
    }

    /// The watch's result for the newest watched paste, or the one at `index`: the person
    /// changed it to `final`, by hand, and sent it a second after the paste, which was `ago`
    /// seconds before now. Results of one message share `message`.
    func fixed(
        _ rig: Rig, to final: String, ending: FieldWatchResult.Ending = .fieldEmptied,
        watched index: Int? = nil, message: UUID = UUID(), ago: TimeInterval = 0
    ) throws -> FieldWatchResult {
        let all = try #require(rig.watcher?.watched)
        let watched = try #require(index.map { all[$0] } ?? all.last)
        return FieldWatchResult(
            take: watched.take, message: message, bundleID: "com.apple.Notes", appName: "Notes",
            pasted: watched.receipt.text, final: final, isAllUser: true, ending: ending,
            pastedAt: .now.addingTimeInterval(-ago), lastEditAfter: 0.5, endedAfter: 1,
            range: ending == .fieldEmptied ? nil : 0..<final.utf16.count)
    }

    // MARK: Learning

    /// The person fixes one uncommon word where it was pasted and sends it: the rule is saved
    /// as learned, from the app the fix was made in, and the pill says so with the keys, and
    /// with the one-time lines since it is the first notice ever.
    @Test func aFixedWordIsLearnedAndAnnounced() async throws {
        try await withRig { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == Self.etme + " ")
            #expect(rig.watcher?.watched.count == 1)
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme))
            #expect(await eventually { rig.notice != nil })
            let record = try #require(rig.records.first)
            #expect(record.replacement == Replacement(spoken: "etme", written: "Aetme"))
            #expect(record.origin == .learned)
            #expect(record.appName == "Notes")
            #expect(rig.vocabulary.vocabulary.learned == ["etme"])
            let notice = try #require(rig.notice)
            #expect(notice.changes == [PreviewNotice.Change(old: "Etme", new: "Aetme")])
            #expect(notice.caption == "Added to your dictionary")
            #expect(notice.showsKeys)
            #expect(notice.showsFirstTimeLines)
            #expect(
                notice.announcement
                    == "Aetme added to your dictionary. Undo with Control Option Z.")
        }
    }

    /// A case-only fix of words one fix is not enough for is kept as evidence, quietly.
    @Test func aFirstFixThatIsNotEnoughIsKeptQuietly() async throws {
        let heard = "open the claude md file in the repo"
        try await withRig(takes: [heard]) { rig in
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: "open the Claude MD file in the repo"))
            #expect(await eventually { (try? rig.store.pendingFixes().count) == 1 })
            let pending = try #require(try rig.store.pendingFixes().first)
            #expect(pending.heard == "claude md")
            #expect(pending.written == "Claude MD")
            #expect(pending.appName == "Notes")
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.records.isEmpty)
            #expect(rig.notice == nil)
        }
    }

    /// Changing what a rule wrote back counts against the rule and asks whether to remove it;
    /// the reverse is never learned. Remove takes it out and puts the pair on never learn.
    @Test func correctingARuleIsAMisfire() async throws {
        try await withRig(setUp: { store in
            try store.learnReplacement(
                Replacement(spoken: "etme", written: "Aetme"), appName: "Slack")
        }) { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == Self.aetme + " ")
            rig.watcher?.deliver(try fixed(rig, to: Self.etme))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.first?.timesReverted == 1)
            let notice = try #require(rig.notice)
            #expect(notice.question == "Your dictionary wrote Aetme. Remove that rule?")
            #expect(notice.caption.hasPrefix("etme to Aetme, learned in Slack, "))
            #expect(notice.action == "Remove")
            // Removing a rule is never one keystroke away.
            #expect(!notice.showsKeys)
            #expect(!rig.coordinator.learning.undoKeyPressed())
            rig.preview.noticeActionFrame = CGRect(x: 0, y: 0, width: 10, height: 10)
            #expect(rig.preview.tapNotice(at: CGPoint(x: 5, y: 5)))
            #expect(rig.records.isEmpty)
            #expect(try rig.store.neverLearnPairs().map(\.heard) == ["etme"])
            #expect(rig.notice?.caption == "Removed from your dictionary")
        }
    }

    /// An everyday heard word never becomes a rule; the written word joins the dictionary as a
    /// word, and the pill says so with Undo, which takes it out again.
    @Test func aFixOfACommonWordAddsTheWrittenWord() async throws {
        try await withRig(takes: ["the post grass server is down again today"]) { rig in
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: "the Postgres server is down again today"))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.vocabulary.vocabulary.words == ["Postgres"])
            #expect(rig.records.isEmpty)
            let notice = try #require(rig.notice)
            #expect(notice.changes == [PreviewNotice.Change(old: "post grass", new: "Postgres")])
            #expect(notice.caption == "Added to your dictionary")
            rig.coordinator.undoLastTake()
            #expect(rig.vocabulary.vocabulary.words.isEmpty)
            #expect(rig.notice?.caption == "Removed from your dictionary")
        }
    }

    /// A word undone from its notice twice goes on never learn, as a rule undone twice does:
    /// the same fix a third time adds nothing. A word added for common heard words and one
    /// added for a fix with digits are undone alike.
    @Test(arguments: [
        (
            "the post grass server is down again today", "the Postgres server is down again today",
            ["post grass", "postgres"]
        ),
        (
            "please switch the model over to gpt for oh for this run",
            "please switch the model over to gpt4o for this run", ["gpt for oh", "gpt4o"]
        ),
    ])
    func aWordUndoneTwiceIsNeverLearned(
        heard: String, written: String, pair: [String]
    )
        async throws
    {
        try await withRig(takes: [heard]) { rig in
            var undone: [String?] = []
            for _ in 0..<2 {
                try await speak(rig)
                rig.watcher?.deliver(try fixed(rig, to: written))
                #expect(await eventually { rig.notice?.caption == "Added to your dictionary" })
                rig.coordinator.undoLastTake()
                #expect(rig.vocabulary.vocabulary.words.isEmpty)
                undone.append(rig.notice?.caption)
                rig.preview.phase = .idle
            }
            #expect(
                undone == [
                    "Removed from your dictionary",
                    "Removed. Undone twice, so it will not be learned again.",
                ])
            let pairs = try rig.store.neverLearnPairs().map { [$0.heard, $0.written] }
            #expect(pairs == [pair])
            try await speak(rig)
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: written))
            // A pair on never learn leaves no trace to wait for, so a wrong add gets a second to
            // show up.
            _ = await eventually(timeout: .seconds(1)) {
                !rig.vocabulary.vocabulary.words.isEmpty || rig.notice != nil
            }
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.vocabulary.vocabulary.words.isEmpty)
            #expect(rig.notice == nil)
            #expect(try rig.store.fixOutcomes(takes: [take]).isEmpty)
        }
    }

    /// A rule learned from common words with the word beside them, undone twice, is never
    /// learned again: not the same phrase, and not the same change beside another word.
    @Test func aPhraseUndoneTwiceIsNeverLearned() async throws {
        let squash = ("you can squash march now", "you can squash merge now")
        let please = ("please march it now", "please merge it now")
        try await withRig(takes: [squash.0, squash.0, squash.0, please.0]) { rig in
            /// Fixes from other takes, enough that this one is the fix made again and again.
            func madeBefore(_ heard: String, _ written: String) throws {
                for _ in 0..<20 {
                    try rig.store.recordPendingFix(
                        PendingFix(heard: heard, written: written, takeID: UUID()))
                }
            }
            for _ in 0..<2 {
                try madeBefore("squash march", "squash merge")
                try await speak(rig)
                rig.watcher?.deliver(try fixed(rig, to: squash.1))
                #expect(await eventually { rig.records.count == 1 })
                #expect(await eventually { rig.notice != nil })
                rig.coordinator.undoLastTake()
                #expect(rig.records.isEmpty)
                rig.preview.phase = .idle
            }
            #expect(rig.notice == nil)
            let pairs = try rig.store.neverLearnPairs().map { [$0.heard, $0.written] }
            #expect(pairs == [["squash march", "squash merge"]])
            let again = [
                ("squash march", "squash merge", squash), ("please march", "please merge", please),
            ]
            for (heard, written, fix) in again {
                try madeBefore(heard, written)
                try await speak(rig)
                rig.watcher?.deliver(try fixed(rig, to: fix.1))
                _ = await eventually(timeout: .seconds(1)) {
                    !rig.records.isEmpty || rig.notice != nil
                }
                await rig.clock.advance(by: .milliseconds(300))
                #expect(rig.records.isEmpty)
                #expect(rig.notice == nil)
            }
        }
    }

    /// The same change learned in two phrases and undone once in each is the change undone
    /// twice: the second undo says so, and a third phrase with the change is not learned.
    @Test func aChangeUndoneOnceInEachOfTwoPhrasesIsNeverLearned() async throws {
        let fixes = [
            (
                "squash march", "squash merge", "you can squash march now",
                "you can squash merge now"
            ),
            ("please march", "please merge", "please march it now", "please merge it now"),
            ("go march", "go merge", "go march it now", "go merge it now"),
        ]
        try await withRig(takes: fixes.map(\.2)) { rig in
            var undone: [String?] = []
            for (heard, written, _, fix) in fixes.prefix(2) {
                for _ in 0..<20 {
                    try rig.store.recordPendingFix(
                        PendingFix(heard: heard, written: written, takeID: UUID()))
                }
                try await speak(rig)
                rig.watcher?.deliver(try fixed(rig, to: fix))
                #expect(await eventually { rig.records.count == 1 })
                #expect(await eventually { rig.notice != nil })
                rig.coordinator.undoLastTake()
                #expect(rig.records.isEmpty)
                undone.append(rig.notice?.caption)
                rig.preview.phase = .idle
            }
            #expect(
                undone == [
                    "Removed from your dictionary",
                    "Removed. Undone twice, so it will not be learned again.",
                ])
            let pairs = try rig.store.neverLearnPairs().map { [$0.heard, $0.written] }
            #expect(pairs == [["please march", "please merge"]])
            let (heard, written, _, fix) = fixes[2]
            for _ in 0..<20 {
                try rig.store.recordPendingFix(
                    PendingFix(heard: heard, written: written, takeID: UUID()))
            }
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: fix))
            _ = await eventually(timeout: .seconds(1)) {
                !rig.records.isEmpty || rig.notice != nil
            }
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.records.isEmpty)
            #expect(rig.notice == nil)
        }
    }

    /// One word fixed twice in one edit is one word added: the pill says one word, and Undo
    /// takes it out once.
    @Test func theSameWordFixedTwiceInOneEditIsAddedOnce() async throws {
        try await withRig(takes: ["the post grass server and the post grass client are down"]) {
            rig in
            try await speak(rig)
            rig.watcher?.deliver(
                try fixed(rig, to: "the Postgres server and the Postgres client are down"))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.vocabulary.vocabulary.words == ["Postgres"])
            let notice = try #require(rig.notice)
            #expect(notice.changes == [PreviewNotice.Change(old: "post grass", new: "Postgres")])
            #expect(notice.caption == "Added to your dictionary")
            rig.coordinator.undoLastTake()
            #expect(rig.vocabulary.vocabulary.words.isEmpty)
            #expect(try rig.store.neverLearnPairs().isEmpty)
        }
    }

    /// A message that changes a learned rule back and adds a word still asks about the rule:
    /// the word is no reason to keep a wrong rule unquestioned.
    @Test func aWordAddedBesideAMisfireStillAsksAboutTheRule() async throws {
        try await withRig(
            takes: ["log into etme and check the post grass server"],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "etme", written: "Aetme"), appName: "Slack")
            }
        ) { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == "log into Aetme and check the post grass server ")
            rig.watcher?.deliver(
                try fixed(rig, to: "log into etme and check the Postgres server"))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.first?.timesReverted == 1)
            #expect(rig.notice?.question == "Your dictionary wrote Aetme. Remove that rule?")
            #expect(rig.notice?.action == "Remove")
            #expect(rig.vocabulary.vocabulary.words == ["Postgres"])
            // Then the word it added, which the question once hid (a digit word, 2026-11-16).
            #expect(
                await rig.clock.run {
                    rig.notice?.changes == [
                        PreviewNotice.Change(old: "post grass", new: "Postgres")
                    ]
                })
            #expect(rig.notice?.caption == "Added to your dictionary")
            #expect(rig.notice?.action == "Undo")
        }
    }

    /// A fix with a digit adds the written word with where it came from, and keeps it on its
    /// take, so it can be found and undone when no notice showed.
    @Test func aWordAddedForADigitIsTracedToItsFix() async throws {
        try await withRig(takes: ["we moved off of 5 trox last quarter for the sync"]) { rig in
            try await speak(rig)
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(
                try fixed(rig, to: "we moved off of 5TROX last quarter for the sync"))
            #expect(await eventually { (try? rig.store.fixOutcomes(takes: [take]))?.count == 1 })
            let outcome = try #require(try rig.store.fixOutcomes(takes: [take]).first)
            #expect(outcome.kind == .addedDigitWord)
            #expect(outcome.spoken == "5 trox")
            #expect(outcome.written == "5TROX")
            let record = try #require(try rig.store.wordRecords().first)
            #expect(record.word == "5TROX")
            #expect(record.origin == .learned)
            #expect(record.heard == "5 trox")
            #expect(record.takeID == take)
        }
    }

    /// Off, the watcher is stopped and no paste is watched; on again, the next paste starts a
    /// new one.
    @Test func turningLearningOffStopsTheWatcher() async throws {
        try await withRig { rig in
            try await speak(rig)
            let first = try #require(rig.watcher)
            rig.coordinator.settings.learnFromFixes = false
            #expect(first.stopped)
            try await speak(rig)
            #expect(rig.watchers().count == 1)
            #expect(first.watched.count == 1)
            rig.coordinator.settings.learnFromFixes = true
            try await speak(rig)
            #expect(rig.watchers().count == 2)
            #expect(rig.watcher?.watched.count == 1)
        }
    }

    @Test func learningIsOffForATakeStartedWithItOff() async throws {
        try await withRig(learn: false) { rig in
            try await speak(rig)
            #expect(rig.watchers().isEmpty)
        }
    }

    /// Words Parakeet v3 heard after Unified heard nothing never teach, so their paste is not
    /// watched.
    @Test func aTakeTheFallbackHeardIsNotWatched() async throws {
        try await withRig(fallback: true) { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == Self.etme + " ")
            #expect(rig.watchers().isEmpty)
        }
    }

    // MARK: The notice

    /// A fix judged while a take runs waits for the take and the pill, then shows.
    @Test func theNoticeWaitsThroughTheNextTakeAndShowsAfter() async throws {
        try await withRig { rig in
            try await speak(rig)
            let result = try fixed(rig, to: Self.aetme)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == fed + 10 })
            #expect(rig.watcher?.takeWillStarts == 1)
            rig.watcher?.deliver(result)
            #expect(await eventually { rig.records.count == 1 })
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == nil)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 2 })
            #expect(await rig.clock.run { rig.notice != nil })
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Etme", new: "Aetme")])
            // The newer take pasted, so Control Option Z stays Undo Last Take.
            #expect(rig.notice?.showsKeys == false)
        }
    }

    /// A take that starts while the notice shows puts it back in the queue: it shows again once
    /// the take is done, and the word stays learned throughout.
    @Test func aTakeStartedOverTheNoticeShowsItAgainAfter() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme))
            #expect(await eventually { rig.notice != nil })
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(rig.notice == nil)
            #expect(rig.preview.phase == .armed)
            #expect(await eventually { rig.recognizer.fed == fed + 10 })
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == nil)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 2 })
            #expect(await rig.clock.run { rig.notice != nil })
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Etme", new: "Aetme")])
            #expect(rig.notice?.showsFirstTimeLines == true)
            #expect(rig.notice?.showsKeys == false)
            #expect(rig.records.map(\.replacement.written) == ["Aetme"])
        }
    }

    /// One message dictated in two takes, a word fixed in each, then sent: one notice for both
    /// words, Control Option Z undoes them since no paste is newer, and Undo removes both.
    @Test func twoWordsFromOneMessageMakeOneNotice() async throws {
        let cubectl = "the cubectl config is wrong again today"
        try await withRig(takes: [Self.etme, cubectl]) { rig in
            try await speak(rig)
            try await speak(rig)
            #expect(rig.watcher?.watched.count == 2)
            let message = UUID()
            let first = try fixed(rig, to: Self.aetme, watched: 0, message: message)
            let second = try fixed(
                rig, to: "the kubectl config is wrong again today", watched: 1, message: message)
            rig.watcher?.deliver(first)
            rig.watcher?.deliver(second)
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.count == 2)
            let notice = try #require(rig.notice)
            #expect(
                notice.changes == [
                    PreviewNotice.Change(old: "Etme", new: "Aetme"),
                    PreviewNotice.Change(old: "cubectl", new: "kubectl"),
                ])
            #expect(notice.caption == "2 words added to your dictionary")
            #expect(notice.showsKeys)
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == notice)
            rig.coordinator.undoLastTake()
            #expect(rig.records.isEmpty)
            #expect(rig.notice?.caption == "Removed from your dictionary")
            #expect(rig.coordinator.canUndo)
        }
    }

    /// The notice counts from the send, not the fix: a word fixed long before the message went
    /// still gets one, and a message sent long ago is learned quietly.
    @Test func theNoticeIsFreshFromTheSend() async throws {
        try await withRig(takes: [Self.etme, "the cubectl config is wrong again today"]) { rig in
            try await speak(rig)
            var result = try fixed(rig, to: Self.aetme, ago: 30)
            result.lastEditAfter = 2
            result.endedAfter = 29
            rig.watcher?.deliver(result)
            #expect(await eventually { rig.notice != nil })
            rig.preview.phase = .idle
            try await speak(rig)
            rig.watcher?.deliver(
                try fixed(rig, to: "the kubectl config is wrong again today", ago: 30))
            #expect(await eventually { rig.records.count == 2 })
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == nil)
        }
    }

    /// Control Option Z belongs to the notice while its paste is the newest: the press undoes
    /// the word, not the paste, and a second press puts the old word back where it is.
    @Test func theUndoKeyIsTheNoticesWhileItsPasteIsTheNewest() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aetme
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            rig.coordinator.undoLastTake()
            #expect(rig.records.isEmpty)
            #expect(rig.coordinator.canUndo)
            let removed = try #require(rig.notice)
            #expect(removed.caption == "Removed from your dictionary")
            #expect(removed.action == "Put back \"Etme\"")
            let pasted = rig.pastes.texts.count
            rig.coordinator.undoLastTake()
            #expect(rig.field.value == "log into  and check the claim")
            #expect(rig.pastes.texts.count == pasted + 1)
            #expect(rig.pastes.texts.last == "Etme")
            #expect(rig.preview.phase == .undone)
            #expect(rig.coordinator.canUndo)
        }
    }

    /// With a newer paste, Control Option Z undoes that paste and leaves the word learned.
    @Test func theUndoKeyStaysUndoLastTakeWhenANewerPasteExists() async throws {
        try await withRig { rig in
            try await speak(rig)
            let first = try fixed(rig, to: Self.aetme)
            try await speak(rig)
            rig.watcher?.deliver(first)
            #expect(await eventually { rig.notice != nil })
            #expect(rig.notice?.showsKeys == false)
            rig.coordinator.undoLastTake()
            #expect(rig.records.count == 1)
            #expect(!rig.coordinator.canUndo)
        }
    }

    /// Undo of a rule that replaced a learned one puts the earlier rule back and says which.
    @Test func undoPutsBackTheLearnedRuleItReplaced() async throws {
        try await withRig { rig in
            try await speak(rig)
            // Since the paste, an earlier fix taught another spelling, and another take was
            // fixed the same way as this one: this fix is the second.
            try rig.store.learnReplacement(Replacement(spoken: "etme", written: "Aitme"))
            try rig.store.recordPendingFix(
                PendingFix(heard: "etme", written: "Aetme", takeID: UUID()))
            rig.vocabulary.reload()
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.map(\.replacement.written) == ["Aetme"])
            rig.coordinator.undoLastTake()
            #expect(rig.records.map(\.replacement.written) == ["Aitme"])
            #expect(rig.notice?.caption == "Removed. Etme is written as Aitme again.")
        }
    }

    /// One notice per paste, and only the first notice ever carries the one-time lines.
    @Test func theOneTimeLinesShowOnce() async throws {
        try await withRig(takes: [Self.etme, "the cubectl config is wrong again today"]) { rig in
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme))
            #expect(await eventually { rig.notice?.showsFirstTimeLines == true })
            rig.preview.phase = .idle
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: "the kubectl config is wrong again today"))
            #expect(await eventually { rig.notice?.changes.first?.new == "kubectl" })
            #expect(rig.notice?.showsFirstTimeLines == false)
        }
    }

    /// After three notices in ten minutes a fourth word is added quietly, but a learned rule
    /// still gets its notice.
    @Test func aLearnedRuleIsAnnouncedAfterNoticesGoQuiet() async throws {
        let words = [
            ("this is thick enough for now", "this is theek enough for now", "theek"),
            ("ping Atlas about the release plan", "ping Athlas about the release plan", "Athlas"),
            ("tell a carrot the build is ready now", "tell Acare the build is ready now", "Acare"),
            (
                "the post grass server is down again today",
                "the Postgres server is down again today", "Postgres"
            ),
        ]
        try await withRig(takes: words.map(\.0) + [Self.etme]) { rig in
            for (index, (_, fixedText, word)) in words.enumerated() {
                try await speak(rig)
                rig.watcher?.deliver(try fixed(rig, to: fixedText))
                #expect(await eventually { rig.vocabulary.vocabulary.words.contains(word) })
                if index < FixLearning.noticesBeforeQuiet {
                    #expect(await eventually { rig.notice?.changes.first?.new == word })
                    rig.preview.phase = .idle
                } else {
                    await rig.clock.advance(by: .milliseconds(300))
                    #expect(rig.notice == nil)
                }
            }
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme))
            #expect(await eventually { rig.records.count == 1 })
            #expect(await eventually { rig.notice != nil })
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Etme", new: "Aetme")])
        }
    }

    // MARK: The Takes line

    /// What a fix did is kept on its take: a word learned with a notice is noted as said, and
    /// one learned quietly, its message sent long ago, is not, so its take's line says it.
    @Test func whatAFixLearnedIsKeptOnItsTake() async throws {
        try await withRig(takes: [Self.etme, "the cubectl config is wrong again today"]) { rig in
            try await speak(rig)
            let first = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: Self.aetme))
            #expect(await eventually { rig.notice != nil })
            #expect(
                await eventually {
                    (try? rig.store.fixOutcomes(takes: [first]))?.map(\.noticed) == [true]
                })
            let learned = try #require(try rig.store.fixOutcomes(takes: [first]).first)
            #expect(learned.kind == .learned)
            #expect(learned.pasted == "Etme")
            #expect(learned.typed == "Aetme")
            #expect(learned.spoken == "etme")
            #expect(learned.written == "Aetme")
            #expect(learned.range == 9..<13)
            rig.preview.phase = .idle
            try await speak(rig)
            let second = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(
                try fixed(rig, to: "the kubectl config is wrong again today", ago: 30))
            #expect(await eventually { rig.records.count == 2 })
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == nil)
            let quiet = try rig.store.fixOutcomes(takes: [second])
            #expect(quiet.map(\.kind) == [.learned])
            #expect(quiet.map(\.noticed) == [false])
            // Undo on the take's line takes the word out, as the notice's Undo does.
            rig.coordinator.learning.undoLearned(spoken: "cubectl")
            #expect(rig.records.map(\.replacement.spoken) == ["etme"])
            #expect(rig.vocabulary.vocabulary.learned == ["etme"])
        }
    }

    /// An everyday heard word is kept on its take with the word added, for its line's Always
    /// write; everyday words on both sides are kept as nothing learned.
    @Test func anEverydayWordIsKeptOnItsTake() async throws {
        try await withRig(takes: [
            "the post grass server is down again today", "clear the cash before you deploy",
        ]) { rig in
            try await speak(rig)
            let first = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: "the Postgres server is down again today"))
            #expect(await eventually { (try? rig.store.fixOutcomes(takes: [first]))?.count == 1 })
            let word = try #require(try rig.store.fixOutcomes(takes: [first]).first)
            #expect(word.kind == .addedWord)
            #expect(word.spoken == "post grass")
            #expect(word.written == "Postgres")
            #expect(word.range == 4..<14)
            // The pill said it, so its line is the short one.
            #expect(await eventually { rig.notice != nil })
            #expect(
                await eventually {
                    (try? rig.store.fixOutcomes(takes: [first]))?.map(\.noticed) == [true]
                })
            try await speak(rig)
            let second = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: "clear the cache before you deploy"))
            #expect(await eventually { (try? rig.store.fixOutcomes(takes: [second]))?.count == 1 })
            let both = try #require(try rig.store.fixOutcomes(takes: [second]).first)
            #expect(both.kind == .everydayWords)
            #expect(both.typed == "cache")
        }
    }

    /// A learned rule changed back a second time is removed, and kept on the take that changed
    /// it back, for its line's Add it back.
    @Test func aRuleRemovedForRevertsIsKeptOnTheTake() async throws {
        try await withRig(setUp: { store in
            try store.learnReplacement(
                Replacement(spoken: "etme", written: "Aetme"), appName: "Slack")
            try store.recordRevert(spoken: "etme")
        }) { rig in
            try await speak(rig)
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: Self.etme))
            #expect(await eventually { rig.records.isEmpty })
            #expect(await eventually { (try? rig.store.fixOutcomes(takes: [take]))?.count == 1 })
            let removed = try #require(try rig.store.fixOutcomes(takes: [take]).first)
            #expect(removed.kind == .ruleRemoved)
            #expect(removed.spoken == "etme")
            #expect(removed.written == "Aetme")
            #expect(removed.reverts == 2)
            #expect(removed.pasted == "Aetme")
        }
    }

    /// One edit that changes a rule's words back in two places is one revert, so a rule never
    /// changed back before is still there after it.
    @Test func aRuleChangedBackTwiceInOneEditCountsOneRevert() async throws {
        let heard = "log into Etme and then ask Etme about the claim"
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "etme", written: "Aetme"), appName: "Slack")
            }
        ) { rig in
            try await speak(rig)
            #expect(
                rig.pastes.texts.last == "log into Aetme and then ask Aetme about the claim ")
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: heard))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.map(\.replacement.spoken) == ["etme"])
            #expect(rig.records.first?.timesReverted == 1)
            #expect(try rig.store.fixOutcomes(takes: [take]).isEmpty)
            #expect(rig.notice?.question == "Your dictionary wrote Aetme. Remove that rule?")
        }
    }

    /// A learned rule whose word the matcher wrote first, as it does for most of them, still
    /// counts as fired.
    @Test func aLearnedRuleTheMatcherWroteForCountsAFiring() async throws {
        try await withRig(
            takes: ["deploy it to zersell today"],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "zersell", written: "Zercel"), appName: "Slack")
            }
        ) { rig in
            // The learned rules the matcher may use are read off the main actor.
            #expect(
                await eventually {
                    !rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                        .isEmpty
                })
            try await speak(rig)
            #expect(rig.pastes.texts.last == "deploy it to Zercel today ")
            #expect(await eventually { rig.records.first?.firedCount == 1 })
        }
    }

    /// A typed rule is given to the matcher too: when the matcher writes its word first, the
    /// rule still counts as fired.
    @Test func aTypedRuleTheMatcherWroteForCountsAFiring() async throws {
        try await withRig(
            takes: ["deploy it to zersell today"],
            setUp: { store in
                try store.setReplacement(Replacement(spoken: "zersell", written: "Zercel"))
            }
        ) { rig in
            #expect(
                await eventually {
                    !rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                        .isEmpty
                })
            try await speak(rig)
            #expect(rig.pastes.texts.last == "deploy it to Zercel today ")
            #expect(await eventually { rig.records.first?.firedCount == 1 })
        }
    }

    /// A rule's word the matcher wrote over the heard words with "'s", or over a near miss of
    /// them, is the rule firing too: the matcher knew the word only from the rule.
    @Test(arguments: [
        ("deploy it to zersell's site", "deploy it to Zercel's site "),
        ("deploy it to zersel today", "deploy it to Zercel today "),
    ])
    func aRuleTheMatcherWroteForOffItsHeardWordsCountsAFiring(
        heard: String, pasted: String
    ) async throws {
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.setReplacement(Replacement(spoken: "zersell", written: "Zercel"))
            }
        ) { rig in
            #expect(
                await eventually {
                    !rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                        .isEmpty
                })
            try await speak(rig)
            #expect(rig.pastes.texts.last == pasted)
            #expect(await eventually { rig.records.first?.firedCount == 1 })
        }
    }

    /// A near miss of two rules that write the same word is neither rule's firing; the one
    /// heard as said is.
    @Test func aNearMissOfTwoRulesWritingTheWordCountsForNeither() {
        let rules = [
            Replacement(spoken: "cube", written: "Kube"),
            Replacement(spoken: "coob", written: "Kube"),
        ]
        #expect(
            FixLearning.rule(theMatcherWrote: "Kube", over: "kub", rules: rules, words: []) == nil)
        #expect(
            FixLearning.rule(theMatcherWrote: "Kube", over: "coob", rules: rules, words: [])
                == rules[1])
    }

    /// The matcher recases a word heard as written, "kubernetes" for "Kubernetes": a rule that
    /// writes the word, from words never heard, did not fire.
    @Test func aRecasedWordIsNoRulesFiring() {
        let rule = Replacement(spoken: "cube nets", written: "Kubernetes")
        #expect(
            DictionaryMatcher(words: [], replacements: [rule]).correct("deploy kubernetes")
                == "deploy Kubernetes")
        #expect(
            FixLearning.rule(
                theMatcherWrote: "Kubernetes", over: "kubernetes", rules: [rule], words: [])
                == nil)
    }

    /// A rule whose spoken side ends in "'s" is its own heard words, even when its written side
    /// is also a dictionary word.
    @Test func aRuleSpokenWithItsOwnPossessiveCountsAFiring() {
        let rule = Replacement(spoken: "macy's", written: "Macy's")
        #expect(
            FixLearning.rule(
                theMatcherWrote: "Macy's", over: "macy's", rules: [rule], words: ["Macy's"])
                == rule)
    }

    /// A stored take keeps what the dictionary changed in it, for the line that traces a word
    /// to its rule.
    @Test func aStoredTakeKeepsWhatTheDictionaryChanged() async throws {
        try await withRig(setUp: { store in
            try store.setReplacement(Replacement(spoken: "etme", written: "Aetme"))
        }) { rig in
            try await speak(rig)
            let take = try #require(try rig.store.takes(limit: 1).first)
            #expect(take.finalText == Self.aetme)
            // The matcher or the rule wrote it, whichever reached it first.
            #expect(take.dictionaryChanges.count == 1)
            let change = try #require(take.dictionaryChanges.first)
            #expect(change.heard == "Etme")
            #expect(change.written == "Aetme")
            #expect(change.range == 9..<14)
        }
    }

    // MARK: Shaping

    /// The provenance path pastes byte for byte what the dictionary and the shaper always did.
    @Test func provenanceLeavesThePastedTextAlone() async throws {
        let heard = "so the tide field thing new line Done um ok"
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.addWord("Tidefield")
                try store.setReplacement(Replacement(spoken: "thing", written: "THING"))
                try store.setReplacement(Replacement(spoken: "um", written: ""))
                try store.setSnippet(Snippet(trigger: "ok", text: "okay then"))
            }
        ) { rig in
            try await speak(rig)
            let words = rig.vocabulary.vocabulary
            let matcher = DictionaryMatcher(words: words.words, replacements: words.replacements)
            let expected = Shaper(replacements: words.replacements, snippets: words.snippets)
                .shape(matcher.correct(heard), mode: .dictate)
            #expect(rig.pastes.texts.last == expected + " ")
            #expect(expected.contains("Tidefield"))
            #expect(expected.contains("THING"))
            // The rule that changed the take counts a firing.
            #expect(
                await eventually {
                    rig.records.first { $0.replacement.spoken == "thing" }?.firedCount == 1
                })
        }
    }
}
