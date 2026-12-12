import AppKit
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

// ADR 0009 D124
@Suite(.serialized) struct TakeCoordinatorLearningTests {
    static let edne = "log into Edne and check the claim"
    static let aedne = "log into Aedne and check the claim"

    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let store: TakeStore
        let vocabulary: VocabularyModel
        let recognizer: FakeRecognizer
        let pastes: PasteLog
        let field: FakeFieldEditor
        let focus: FakeFocus
        let clock: TestClock
        let watchers: () -> [FakeWatcher]

        var watcher: FakeWatcher? { watchers().last }

        var records: [ReplacementRecord] {
            (try? store.replacementRecords()) ?? []
        }

        var notice: PreviewNotice? {
            preview.phase.notice
        }
    }

    func withRig(
        takes: [String] = [edne], learn: Bool = true, fallback: Bool = false,
        setUp: (TakeStore) throws -> Void = { _ in }, _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-learning-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let defaults = TestDefaults()
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try setUp(store)
            let recognizer = FakeRecognizer(takes: takes, fallback: fallback)
            let pastes = PasteLog()
            let field = FakeFieldEditor()
            let focus = FakeFocus()
            let made = MadeWatchers()
            let clock = TestClock()
            defer { clock.stop() }
            var parts = TakeCoordinator.Parts()
            parts.clock = clock
            parts.quietLanding()
            // ADR 0013 D233
            parts.otherAudio = FakeOtherAudio(audible: false)
            parts.capture = FakeCapture()
            parts.recognizer = recognizer
            parts.focus = focus
            parts.accessibility = FakeAccessibility()
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.undoer = { Undoer(field: field, events: pastes, writes: $0, clock: clock) }
            parts.fieldEditor = field
            parts.watcher = { _, onResult in made.make(onResult) }
            parts.spellChecker = KnowingSpellChecker()
            parts.defaults = defaults
            parts.rawShortcutHeld = { false }
            let preview = PreviewModel(clock: clock)
            let vocabulary = VocabularyModel()
            vocabulary.store = store
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(), vocabulary: vocabulary,
                settings: Settings(
                    locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: learn),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            try await body(
                Rig(
                    coordinator: coordinator, preview: preview, store: store,
                    vocabulary: vocabulary, recognizer: recognizer, pastes: pastes, field: field,
                    focus: focus, clock: clock, watchers: { made.all }))
            #expect(recognizer.violations.isEmpty)
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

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

    func speak(_ rig: Rig) async throws {
        let fed = rig.recognizer.fed
        let stored = try rig.store.takes(limit: 100).count
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed == fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
        await finish(rig, stored: stored + 1)
    }

    // ADR 0013 D237
    func finish(_ rig: Rig, stored: Int) async {
        let isStored = await eventually { (try? rig.store.takes(limit: 100).count) == stored }
        // ADR 0013 D390
        #expect(
            isStored,
            "take \(rig.coordinator.takePhases), clock sleepers \(rig.clock.pending)")
        #expect(await eventually { !rig.coordinator.hasTakeInFlight })
        #expect(await rig.clock.run { rig.preview.phase == .idle })
    }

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
            range: ending == .fieldEmptied ? nil : 0..<final.utf16.count,
            pid: watched.receipt.pid)
    }

    // ADR 0009 D125
    @Test func aFixedWordIsLearnedAndAnnounced() async throws {
        try await withRig { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == Self.edne + " ")
            #expect(rig.watcher?.watched.count == 1)
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            #expect(await eventually { rig.notice != nil })
            let record = try #require(rig.records.first)
            #expect(record.replacement == Replacement(spoken: "edne", written: "Aedne"))
            #expect(record.origin == .learned)
            #expect(record.appName == "Notes")
            #expect(rig.vocabulary.vocabulary.learned == ["edne"])
            let notice = try #require(rig.notice)
            #expect(notice.changes == [PreviewNotice.Change(old: "Edne", new: "Aedne")])
            #expect(notice.caption == "Added to your dictionary")
            #expect(notice.showsKeys)
            #expect(notice.showsFirstTimeLines)
            #expect(
                notice.announcement
                    == "Aedne added to your dictionary. Undo with Control Option Z.")
        }
    }

    // ADR 0009 D126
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

    // ADR 0009 D127
    @Test func correctingARuleIsAMisfire() async throws {
        try await withRig(setUp: { store in
            try store.learnReplacement(
                Replacement(spoken: "edne", written: "Aedne"), appName: "Slack")
        }) { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == Self.aedne + " ")
            rig.watcher?.deliver(try fixed(rig, to: Self.edne))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.first?.timesReverted == 1)
            let notice = try #require(rig.notice)
            #expect(notice.question == "Your dictionary wrote Aedne. Remove that rule?")
            #expect(notice.caption.hasPrefix("edne to Aedne, learned in Slack, "))
            #expect(notice.action == "Remove")
            #expect(!notice.showsKeys)
            #expect(await !rig.coordinator.learning.undoKeyPressed())
            rig.preview.noticeActionFrame = CGRect(x: 0, y: 0, width: 10, height: 10)
            #expect(rig.preview.tapNotice(at: CGPoint(x: 5, y: 5)))
            #expect(rig.records.isEmpty)
            #expect(try rig.store.neverLearnPairs().map(\.heard) == ["edne"])
            #expect(rig.notice?.caption == "Removed from your dictionary")
        }
    }

    // ADR 0009 D128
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
            await rig.coordinator.undoLastTake()
            #expect(rig.vocabulary.vocabulary.words.isEmpty)
            #expect(rig.notice?.caption == "Removed from your dictionary")
        }
    }

    // ADR 0009 D129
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
                await rig.coordinator.undoLastTake()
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
            await rig.coordinator.learning.weighed()
            #expect(rig.vocabulary.vocabulary.words.isEmpty)
            #expect(rig.notice == nil)
            #expect(try rig.store.fixOutcomes(takes: [take]).isEmpty)
        }
    }

    // ADR 0009 D130
    @Test func aPhraseUndoneTwiceIsNeverLearned() async throws {
        let squash = ("you can squash march now", "you can squash merge now")
        let please = ("please march it now", "please merge it now")
        try await withRig(takes: [squash.0, squash.0, squash.0, please.0]) { rig in
            // ADR 0009 D131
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
                await rig.coordinator.undoLastTake()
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
                await rig.coordinator.learning.weighed()
                #expect(rig.records.isEmpty)
                #expect(rig.notice == nil)
            }
        }
    }

    // ADR 0009 D132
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
                await rig.coordinator.undoLastTake()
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
            await rig.coordinator.learning.weighed()
            #expect(rig.records.isEmpty)
            #expect(rig.notice == nil)
        }
    }

    // ADR 0009 D133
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
            await rig.coordinator.undoLastTake()
            #expect(rig.vocabulary.vocabulary.words.isEmpty)
            #expect(try rig.store.neverLearnPairs().isEmpty)
        }
    }

    // ADR 0009 D134
    @Test func aWordAddedBesideAMisfireStillAsksAboutTheRule() async throws {
        try await withRig(
            takes: ["log into edne and check the post grass server"],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "edne", written: "Aedne"), appName: "Slack")
            }
        ) { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == "log into Aedne and check the post grass server ")
            rig.watcher?.deliver(
                try fixed(rig, to: "log into edne and check the Postgres server"))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.first?.timesReverted == 1)
            #expect(rig.notice?.question == "Your dictionary wrote Aedne. Remove that rule?")
            #expect(rig.notice?.action == "Remove")
            #expect(rig.vocabulary.vocabulary.words == ["Postgres"])
            // ADR 0009 D135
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

    // ADR 0009 D136
    @Test func aWordAddedForADigitIsTracedToItsFix() async throws {
        try await withRig(takes: ["we moved off of 5 tran last quarter for the sync"]) { rig in
            try await speak(rig)
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(
                try fixed(rig, to: "we moved off of 5TRAN last quarter for the sync"))
            #expect(await eventually { (try? rig.store.fixOutcomes(takes: [take]))?.count == 1 })
            let outcome = try #require(try rig.store.fixOutcomes(takes: [take]).first)
            #expect(outcome.kind == .addedDigitWord)
            #expect(outcome.spoken == "5 tran")
            #expect(outcome.written == "5TRAN")
            let record = try #require(try rig.store.wordRecords().first)
            #expect(record.word == "5TRAN")
            #expect(record.origin == .learned)
            #expect(record.heard == "5 tran")
            #expect(record.takeID == take)
        }
    }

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

    // ADR 0009 D137
    @Test func aTakeTheFallbackHeardIsNotWatched() async throws {
        try await withRig(fallback: true) { rig in
            try await speak(rig)
            #expect(rig.pastes.texts.last == Self.edne + " ")
            #expect(rig.watchers().isEmpty)
        }
    }

    // ADR 0009 D138
    @Test func theNoticeWaitsThroughTheNextTakeAndShowsAfter() async throws {
        try await withRig { rig in
            try await speak(rig)
            let result = try fixed(rig, to: Self.aedne)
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
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Edne", new: "Aedne")])
            // ADR 0009 D139
            #expect(rig.notice?.showsKeys == false)
        }
    }

    @Test func aWaitingNoticeShowsWhenThePillGoesIdle() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.preview.phase = .finalizing
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            await rig.coordinator.learning.weighed()
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.records.count == 1)
            #expect(rig.notice == nil)
            rig.preview.phase = .idle
            #expect(await eventually { rig.notice != nil })
        }
    }

    @Test func aWaitingNoticeShowsWhenTheTakeEnds() async throws {
        try await withRig { rig in
            try await speak(rig)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == fed + 10 })
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            await rig.coordinator.learning.weighed()
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.records.count == 1)
            #expect(rig.notice == nil)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.notice != nil })
        }
    }

    @Test func aWaitingNoticeShowsWhenABackgroundTakeFinishes() async throws {
        try await withRig { rig in
            try await speak(rig)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == fed + 10 })
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            await rig.coordinator.learning.weighed()
            #expect(rig.records.count == 1)
            #expect(rig.notice == nil)
            rig.coordinator.hotkeyEvent(.up)
            rig.coordinator.hotkeyEvent(.down)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(rig.preview.phase == .idle)
            #expect(rig.coordinator.takePhases.contains("finalizing"))
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 2 })
            #expect(await eventually { rig.notice != nil })
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Edne", new: "Aedne")])
        }
    }

    // ADR 0011 D389
    @Test func theNoticeShowsAfterThePillsWindowHides() async throws {
        try await withRig { rig in
            let panel = PreviewPanel(model: rig.preview)
            defer { panel.orderOut(nil) }
            panel.fixedFrame = CGRect(
                origin: CGPoint(x: -30_000, y: -30_000), size: panel.frame.size)
            try await speak(rig)
            rig.preview.setTranscript(committed: Self.edne, volatile: "")
            rig.preview.phase = .finalizing
            #expect(await eventually { rig.preview.isPresented })
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            await rig.coordinator.learning.weighed()
            #expect(rig.records.count == 1)
            #expect(rig.notice == nil)
            let preview = rig.preview
            var presentedAsTheNoticeShowed: [Bool] = []
            preview.announce = { _ in
                guard preview.phase.notice != nil else { return }
                presentedAsTheNoticeShowed.append(preview.isPresented)
            }
            rig.preview.phase = .idle
            #expect(rig.notice == nil)
            #expect(await eventually { rig.notice != nil })
            #expect(presentedAsTheNoticeShowed == [false])
            #expect(await eventually { rig.preview.isPresented })
        }
    }

    // ADR 0011 D389
    @Test func aPhaseSetRightAfterIdleLeavesTheNoticeWaiting() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.preview.phase = .finalizing
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            await rig.coordinator.learning.weighed()
            #expect(rig.records.count == 1)
            #expect(rig.notice == nil)
            PreviewDemo.armed.apply(to: rig.preview)
            #expect(rig.preview.phase == .armed)
            rig.preview.phase = .idle
            #expect(await eventually { rig.notice != nil })
        }
    }

    // ADR 0009 D140
    @Test func aTakeStartedOverTheNoticeShowsItAgainAfter() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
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
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Edne", new: "Aedne")])
            #expect(rig.notice?.showsFirstTimeLines == true)
            #expect(rig.notice?.showsKeys == false)
            #expect(rig.records.map(\.replacement.written) == ["Aedne"])
        }
    }

    // ADR 0009 D141
    @Test func twoWordsFromOneMessageMakeOneNotice() async throws {
        let cubectl = "the cubectl config is wrong again today"
        try await withRig(takes: [Self.edne, cubectl]) { rig in
            try await speak(rig)
            try await speak(rig)
            #expect(rig.watcher?.watched.count == 2)
            let message = UUID()
            let first = try fixed(rig, to: Self.aedne, watched: 0, message: message)
            let second = try fixed(
                rig, to: "the kubectl config is wrong again today", watched: 1, message: message)
            rig.watcher?.deliver(first)
            rig.watcher?.deliver(second)
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.count == 2)
            let notice = try #require(rig.notice)
            #expect(
                notice.changes == [
                    PreviewNotice.Change(old: "Edne", new: "Aedne"),
                    PreviewNotice.Change(old: "cubectl", new: "kubectl"),
                ])
            #expect(notice.caption == "2 words added to your dictionary")
            #expect(notice.showsKeys)
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == notice)
            await rig.coordinator.undoLastTake()
            #expect(rig.records.isEmpty)
            #expect(rig.notice?.caption == "Removed from your dictionary")
            #expect(rig.coordinator.canUndo)
        }
    }

    // ADR 0009 D142
    @Test func theNoticeIsFreshFromTheSend() async throws {
        try await withRig(takes: [Self.edne, "the cubectl config is wrong again today"]) { rig in
            try await speak(rig)
            var result = try fixed(rig, to: Self.aedne, ago: 30)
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

    // ADR 0009 D143
    @Test func theUndoKeyIsTheNoticesWhileItsPasteIsTheNewest() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            await rig.coordinator.undoLastTake()
            #expect(rig.records.isEmpty)
            #expect(rig.coordinator.canUndo)
            let removed = try #require(rig.notice)
            #expect(removed.caption == "Removed from your dictionary")
            #expect(removed.action == "Put back \"Edne\"")
            let pasted = rig.pastes.texts.count
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == "log into  and check the claim")
            #expect(rig.pastes.texts.count == pasted + 1)
            #expect(rig.pastes.texts.last == "Edne")
            #expect(rig.preview.phase == .undone)
            #expect(rig.coordinator.canUndo)
        }
    }

    @Test func aPutBackNeverAsksTheAppOnTheMainThread() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            rig.field.asks.clear()
            rig.focus.asks.clear()
            await rig.coordinator.undoLastTake()
            #expect(rig.notice?.action == "Put back \"Edne\"")
            await rig.coordinator.undoLastTake()
            #expect(rig.pastes.texts.last == "Edne")
            #expect(rig.preview.phase == .undone)
            #expect(rig.field.asks.all > 0)
            #expect(rig.field.asks.onMain == 0)
            #expect(rig.field.asks.onSwiftPool == 0)
            #expect(rig.focus.asks.all > 0)
            #expect(rig.focus.asks.onMain == 0)
            #expect(rig.focus.asks.onSwiftPool == 0)
        }
    }

    @Test func aPutBackLeavesTheWordOnTheClipboardWhenTheFocusMovesAfterTheDeletion()
        async throws
    {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            await rig.coordinator.undoLastTake()
            #expect(rig.notice?.action == "Put back \"Edne\"")
            rig.field.movesFocusAfterDeletion = true
            let strokes = rig.pastes.strokes
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == "log into  and check the claim")
            #expect(rig.pastes.strokes == strokes)
            #expect(rig.pastes.texts.last == "Edne")
            #expect(rig.preview.phase == .clipboardFallback)
        }
    }

    @Test func aPutBackChecksTheFieldLastBeforePasting() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            await rig.coordinator.undoLastTake()
            #expect(rig.notice?.action == "Put back \"Edne\"")
            let strokes = rig.pastes.strokes
            rig.focus.gate.close()
            let putBack = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.focus.gate.isHolding })
            rig.field.moveFocus()
            rig.focus.gate.release()
            await putBack.value
            #expect(rig.pastes.strokes == strokes)
            #expect(rig.preview.phase == .clipboardFallback)
        }
    }

    // ADR 0009 D33
    @Test func aSecondUndoWhileTheNoticeAsksAboutItsWordLeavesTheTakeAlone() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            rig.field.gate.close()
            let undo = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.field.gate.isHolding })
            let again = Task.immediate { await rig.coordinator.undoLastTake() }
            rig.field.gate.release()
            await undo.value
            await again.value
            #expect(rig.records.isEmpty)
            #expect(rig.notice?.action == "Put back \"Edne\"")
            #expect(rig.field.value == Self.aedne)
            #expect(rig.coordinator.canUndo)
        }
    }

    // ADR 0009 D33
    @Test func aSecondUndoWhileTheWordGoesBackLeavesTheTakeAlone() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            await rig.coordinator.undoLastTake()
            #expect(rig.notice?.action == "Put back \"Edne\"")
            rig.field.gate.close()
            let putBack = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.field.gate.isHolding })
            let again = Task.immediate { await rig.coordinator.undoLastTake() }
            rig.field.gate.release()
            await putBack.value
            await again.value
            #expect(rig.pastes.texts.last == "Edne")
            #expect(rig.preview.phase == .undone)
            #expect(rig.coordinator.canUndo)
        }
    }

    // ADR 0005 D253
    @Test func aStaleUndoLeavesANewerTakesPillAlone() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.edne + " "
            rig.field.showsSelection = false
            let undo = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.field.isWatched })
            try await startsATakeAsTheWaitEnds(rig)
            await undo.value
            #expect(rig.preview.phase == .listening)
            rig.coordinator.hotkeyEvent(.up)
            await finish(rig, stored: 2)
        }
    }

    // ADR 0005 D253
    @Test func aStalePutBackLeavesANewerTakesPillAlone() async throws {
        try await withRig { rig in
            try await speak(rig)
            rig.field.value = Self.aedne
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne, ending: .timedOut))
            #expect(await eventually { rig.notice?.showsKeys == true })
            await rig.coordinator.undoLastTake()
            #expect(rig.notice?.caption == "Removed from your dictionary")
            rig.field.showsSelection = false
            let putBack = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.field.isWatched })
            try await startsATakeAsTheWaitEnds(rig)
            await putBack.value
            #expect(rig.preview.phase == .listening)
            rig.coordinator.hotkeyEvent(.up)
            await finish(rig, stored: 2)
        }
    }

    // ADR 0013 D409
    func startsATakeAsTheWaitEnds(_ rig: Rig) async throws {
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.preview.phase == .listening })
        try #require(
            await eventually {
                rig.clock.deadlines.contains(rig.clock.now.advanced(by: Undoer.selectionDeadline))
            }, "the undo's wait for a selection has started: \(rig.clock.pending)")
        await rig.clock.advance(by: Undoer.selectionDeadline)
    }

    // ADR 0009 D144
    @Test func theUndoKeyStaysUndoLastTakeWhenANewerPasteExists() async throws {
        try await withRig { rig in
            try await speak(rig)
            let first = try fixed(rig, to: Self.aedne)
            try await speak(rig)
            rig.watcher?.deliver(first)
            #expect(await eventually { rig.notice != nil })
            #expect(rig.notice?.showsKeys == false)
            await rig.coordinator.undoLastTake()
            #expect(rig.records.count == 1)
            #expect(!rig.coordinator.canUndo)
        }
    }

    // ADR 0009 D145
    @Test func undoPutsBackTheLearnedRuleItReplaced() async throws {
        try await withRig { rig in
            try await speak(rig)
            try rig.store.learnReplacement(Replacement(spoken: "edne", written: "Aidne"))
            try rig.store.recordPendingFix(
                PendingFix(heard: "edne", written: "Aedne", takeID: UUID()))
            rig.vocabulary.reload()
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.map(\.replacement.written) == ["Aedne"])
            await rig.coordinator.undoLastTake()
            #expect(rig.records.map(\.replacement.written) == ["Aidne"])
            #expect(rig.notice?.caption == "Removed. Edne is written as Aidne again.")
        }
    }

    // ADR 0009 D146
    @Test func theOneTimeLinesShowOnce() async throws {
        try await withRig(takes: [Self.edne, "the cubectl config is wrong again today"]) { rig in
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            #expect(await eventually { rig.notice?.showsFirstTimeLines == true })
            rig.preview.phase = .idle
            try await speak(rig)
            rig.watcher?.deliver(try fixed(rig, to: "the kubectl config is wrong again today"))
            #expect(await eventually { rig.notice?.changes.first?.new == "kubectl" })
            #expect(rig.notice?.showsFirstTimeLines == false)
        }
    }

    // ADR 0009 D147
    @Test func aLearnedRuleIsAnnouncedAfterNoticesGoQuiet() async throws {
        let words = [
            ("this is thick enough for now", "this is theek enough for now", "theek"),
            ("ping Rita about the release plan", "ping Ritha about the release plan", "Ritha"),
            ("tell a mirror the build is ready now", "tell Amire the build is ready now", "Amire"),
            (
                "the post grass server is down again today",
                "the Postgres server is down again today", "Postgres"
            ),
        ]
        try await withRig(takes: words.map(\.0) + [Self.edne]) { rig in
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
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            #expect(await eventually { rig.records.count == 1 })
            #expect(await eventually { rig.notice != nil })
            #expect(rig.notice?.changes == [PreviewNotice.Change(old: "Edne", new: "Aedne")])
        }
    }

    // ADR 0009 D148
    @Test func whatAFixLearnedIsKeptOnItsTake() async throws {
        try await withRig(takes: [Self.edne, "the cubectl config is wrong again today"]) { rig in
            try await speak(rig)
            let first = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: Self.aedne))
            #expect(await eventually { rig.notice != nil })
            #expect(
                await eventually {
                    (try? rig.store.fixOutcomes(takes: [first]))?.map(\.noticed) == [true]
                })
            let learned = try #require(try rig.store.fixOutcomes(takes: [first]).first)
            #expect(learned.kind == .learned)
            #expect(learned.pasted == "Edne")
            #expect(learned.typed == "Aedne")
            #expect(learned.spoken == "edne")
            #expect(learned.written == "Aedne")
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
            rig.coordinator.learning.undoLearned(spoken: "cubectl")
            #expect(rig.records.map(\.replacement.spoken) == ["edne"])
            #expect(rig.vocabulary.vocabulary.learned == ["edne"])
        }
    }

    // ADR 0009 D149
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

    // ADR 0009 D150
    @Test func aRuleRemovedForRevertsIsKeptOnTheTake() async throws {
        try await withRig(setUp: { store in
            try store.learnReplacement(
                Replacement(spoken: "edne", written: "Aedne"), appName: "Slack")
            try store.recordRevert(spoken: "edne")
        }) { rig in
            try await speak(rig)
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: Self.edne))
            #expect(await eventually { rig.records.isEmpty })
            #expect(await eventually { (try? rig.store.fixOutcomes(takes: [take]))?.count == 1 })
            let removed = try #require(try rig.store.fixOutcomes(takes: [take]).first)
            #expect(removed.kind == .ruleRemoved)
            #expect(removed.spoken == "edne")
            #expect(removed.written == "Aedne")
            #expect(removed.reverts == 2)
            #expect(removed.pasted == "Aedne")
        }
    }

    // ADR 0009 D151
    @Test func aRuleChangedBackTwiceInOneEditCountsOneRevert() async throws {
        let heard = "log into Edne and then ask Edne about the claim"
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "edne", written: "Aedne"), appName: "Slack")
            }
        ) { rig in
            try await speak(rig)
            #expect(
                rig.pastes.texts.last == "log into Aedne and then ask Aedne about the claim ")
            let take = try #require(rig.watcher?.watched.last?.take)
            rig.watcher?.deliver(try fixed(rig, to: heard))
            #expect(await eventually { rig.notice != nil })
            #expect(rig.records.map(\.replacement.spoken) == ["edne"])
            #expect(rig.records.first?.timesReverted == 1)
            #expect(try rig.store.fixOutcomes(takes: [take]).isEmpty)
            #expect(rig.notice?.question == "Your dictionary wrote Aedne. Remove that rule?")
        }
    }

    // ADR 0009 D152
    @Test func aLearnedRuleTheMatcherWroteForCountsAFiring() async throws {
        try await withRig(
            takes: ["deploy it to versell today"],
            setUp: { store in
                try store.learnReplacement(
                    Replacement(spoken: "versell", written: "Vercel"), appName: "Slack")
            }
        ) { rig in
            // ADR 0009 D153
            #expect(
                await eventually {
                    !rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                        .isEmpty
                })
            try await speak(rig)
            #expect(rig.pastes.texts.last == "deploy it to Vercel today ")
            #expect(await eventually { rig.records.first?.firedCount == 1 })
        }
    }

    // ADR 0008 D94
    @Test func aTypedRuleTheMatcherWroteForCountsAFiring() async throws {
        try await withRig(
            takes: ["deploy it to versell today"],
            setUp: { store in
                try store.setReplacement(Replacement(spoken: "versell", written: "Vercel"))
            }
        ) { rig in
            #expect(
                await eventually {
                    !rig.coordinator.learning.matcherReplacements(rig.vocabulary.vocabulary)
                        .isEmpty
                })
            try await speak(rig)
            #expect(rig.pastes.texts.last == "deploy it to Vercel today ")
            #expect(await eventually { rig.records.first?.firedCount == 1 })
        }
    }

    // ADR 0009 D154
    @Test(arguments: [
        ("deploy it to versell's site", "deploy it to Vercel's site "),
        ("deploy it to versel today", "deploy it to Vercel today "),
    ])
    func aRuleTheMatcherWroteForOffItsHeardWordsCountsAFiring(
        heard: String, pasted: String
    ) async throws {
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.setReplacement(Replacement(spoken: "versell", written: "Vercel"))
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

    // ADR 0009 D155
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

    // ADR 0009 D156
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

    // ADR 0009 D157
    @Test func aRuleSpokenWithItsOwnPossessiveCountsAFiring() {
        let rule = Replacement(spoken: "macy's", written: "Macy's")
        #expect(
            FixLearning.rule(
                theMatcherWrote: "Macy's", over: "macy's", rules: [rule], words: ["Macy's"])
                == rule)
    }

    // ADR 0009 D158
    @Test func aStoredTakeKeepsWhatTheDictionaryChanged() async throws {
        try await withRig(setUp: { store in
            try store.setReplacement(Replacement(spoken: "edne", written: "Aedne"))
        }) { rig in
            try await speak(rig)
            let take = try #require(try rig.store.takes(limit: 1).first)
            #expect(take.finalText == Self.aedne)
            #expect(take.dictionaryChanges.count == 1)
            let change = try #require(take.dictionaryChanges.first)
            #expect(change.heard == "Edne")
            #expect(change.written == "Aedne")
            #expect(change.range == 9..<14)
        }
    }

    @Test func aLearnedRuleOutOfReachStillHoldsItsLetters() async throws {
        try await withRig(
            takes: ["the MDA for iron"],
            setUp: { store in
                try store.addWord("Emdia")
                try store.learnReplacement(
                    Replacement(spoken: "mda", written: "minimum daily amount"), appName: "Notes")
                try store.recordRevert(spoken: "mda")
            }
        ) { rig in
            #expect(
                await eventually {
                    rig.vocabulary.vocabulary.learnedReplacements.map(\.spoken) == ["mda"]
                })
            try await speak(rig)
            #expect(rig.pastes.texts.last == "the MINIMUM DAILY AMOUNT for iron ")
        }
    }

    @Test func aSnippetTriggerHoldsItsLetters() async throws {
        try await withRig(
            takes: ["open MDA now"],
            setUp: { store in
                try store.addWord("Emdia")
                try store.setSnippet(Snippet(trigger: "MDA", text: "Monthly Data Audit"))
            }
        ) { rig in
            #expect(await eventually { rig.vocabulary.vocabulary.snippets.count == 1 })
            try await speak(rig)
            #expect(rig.pastes.texts.last == "open Monthly Data Audit now ")
        }
    }

    // ADR 0008 D95
    @Test func provenanceLeavesThePastedTextAlone() async throws {
        let heard = "so the tail scale thing new line Done um ok"
        try await withRig(
            takes: [heard],
            setUp: { store in
                try store.addWord("Tailscale")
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
            #expect(expected.contains("Tailscale"))
            #expect(expected.contains("THING"))
            #expect(
                await eventually {
                    rig.records.first { $0.replacement.spoken == "thing" }?.firedCount == 1
                })
        }
    }
}
