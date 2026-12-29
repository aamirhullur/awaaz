import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz

@Suite struct MissedTakeTests {
    static let receipt = Receipt(
        appName: "Notes", bundleID: "com.apple.Notes", text: "Hello, world. ", pid: 42)

    static func record(
        finalText: String = "Hello, world.", mode: TakeMode = .dictate, receipt: Receipt? = nil,
        startedAt: Date = .now, appName: String? = "Notes"
    ) -> TakeRecord {
        TakeRecord(
            startedAt: startedAt, durationMs: 2000, rawText: "hello world", finalText: finalText,
            mode: mode, appBundleID: "com.apple.Notes", appName: appName, receipt: receipt)
    }

    @Test func aTakeWithoutAReceiptDidNotLand() {
        #expect(MissedTake.didNotLand(Self.record()))
        #expect(HistoryRow(Self.record()).didNotLand)
    }

    // ADR 0001 D83
    @Test func aCancelledTakeIsNoMissUntilItIsPastedAgain() {
        var record = Self.record()
        record.cancelled = true
        #expect(!HistoryRow(record).didNotLand)
        #expect(HistoryRow(record).isCancelled)
        record.receipt = Self.receipt
        #expect(!HistoryRow(record).isCancelled)
    }

    @Test(arguments: ["", " ", "\n\t"])
    func aBlankTakeIsNeverAMiss(text: String) {
        #expect(!MissedTake.didNotLand(Self.record(finalText: text)))
    }

    @Test(arguments: [TakeMode.raw, .rewrite(selection: "make it shorter")])
    func rawAndRewriteTakesMissLikeAnyOther(mode: TakeMode) {
        #expect(MissedTake.didNotLand(Self.record(mode: mode)))
        #expect(!MissedTake.didNotLand(Self.record(mode: mode, receipt: Self.receipt)))
    }

    @Test func onlyAMissedPasteLeavesACaption() {
        #expect(PasteAgainOutcome.pasted.caption == nil)
        #expect(
            PasteAgainOutcome.copied(focusReturned: false).caption == "Copied, paste with Cmd-V")
        #expect(PasteAgainOutcome.copied(focusReturned: true).caption == "Copied, paste with Cmd-V")
        #expect(PasteAgainOutcome.refused.caption?.contains("password") == true)
        #expect(PasteAgainOutcome.failed("The take could not be read").caption != nil)
    }

    @Test func thePillShowsOnlyOverTheAppTheFocusWentBackTo() {
        #expect(PasteAgainOutcome.pasted.pill == .inserted)
        #expect(PasteAgainOutcome.copied(focusReturned: true).pill == .clipboardFallback)
        #expect(PasteAgainOutcome.copied(focusReturned: false).pill == nil)
        #expect(
            PasteAgainOutcome.refused.pill == .error(PreviewPhase.passwordFieldCaption))
        #expect(PasteAgainOutcome.failed("no").pill == nil)
    }

    func withHistory(_ body: (HistoryModel, TakeStore) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-missed-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let history = HistoryModel()
        history.store = store
        try await body(history, store)
    }

    @Test func todaysMissesAreCounted() async throws {
        try await withHistory { history, store in
            try store.save(Self.record(), audioData: nil)
            try store.save(Self.record(receipt: Self.receipt), audioData: nil)
            try store.save(
                Self.record(startedAt: .now.addingTimeInterval(-3 * 86_400)), audioData: nil)
            history.reload()
            #expect(history.missedTodayCount == 1)
        }
    }

    @Test func theDidNotLandChipFiltersToTheMisses() async throws {
        try await withHistory { history, store in
            let missed = Self.record(appName: "Mail")
            let landed = Self.record(receipt: Self.receipt)
            try store.save(missed, audioData: nil)
            try store.save(landed, audioData: nil)
            history.reload()
            #expect(history.chips.last == HistoryChip(filter: .missed, count: 1))
            #expect(history.chips.first == HistoryChip(filter: .all, count: 2))
            history.filter = .missed
            #expect(history.filteredRows.map(\.id) == [missed.id])
            history.filter = .app("Notes")
            #expect(history.filteredRows.map(\.id) == [landed.id])
        }
    }

    @Test func aDayWithoutMissesHasNoDidNotLandChip() async throws {
        try await withHistory { history, store in
            try store.save(Self.record(receipt: Self.receipt), audioData: nil)
            history.reload()
            #expect(!history.chips.contains { $0.filter == .missed })
        }
    }

    @Test func aLandedPasteClearsTheMarkerAndLeavesNoCaption() async throws {
        try await withHistory { history, store in
            let take = Self.record()
            try store.save(take, audioData: nil)
            history.reload()
            history.filter = .missed
            history.pasteAgainAction = { id in
                try? store.update(id: id, receipt: Self.receipt)
                return .pasted
            }
            await history.pasteAgain(take.id)
            #expect(history.rows.first?.didNotLand == false)
            #expect(history.missedTodayCount == 0)
            #expect(history.pasteAgainNote == nil)
            #expect(history.pastingAgain == nil)
            // ADR 0011 D338
            #expect(history.chips.last == HistoryChip(filter: .missed, count: 0))
        }
    }

    @Test func aCopyLeavesItsCaptionUnderTheTake() async throws {
        try await withHistory { history, store in
            let take = Self.record()
            try store.save(take, audioData: nil)
            history.reload()
            history.pasteAgainAction = { _ in .copied(focusReturned: false) }
            await history.pasteAgain(take.id)
            #expect(
                history.pasteAgainNote
                    == PasteAgainNote(take: take.id, caption: "Copied, paste with Cmd-V"))
            #expect(history.rows.first?.didNotLand == true)
        }
    }

    struct Rig {
        let coordinator: TakeCoordinator
        let history: HistoryModel
        let preview: PreviewModel
        let store: TakeStore
        let pastes: PasteLog
        let focusReturn: FakeFocusReturn
        let recognizer: FakeRecognizer
    }

    func withRig(
        returnsFocus: Bool = true, focus: any FocusReading = FakeFocus(), front: FrontApp? = nil,
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-paste-again-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let pastes = PasteLog()
            let focusReturn = FakeFocusReturn(returns: returnsFocus)
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            parts.frontApp = { front }
            // ADR 0013 D233
            parts.otherAudio = FakeOtherAudio(playing: nil)
            parts.capture = FakeCapture()
            let recognizer = FakeRecognizer(live: "hello world")
            parts.recognizer = recognizer
            parts.focus = focus
            parts.accessibility = FakeAccessibility()
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.focusReturn = focusReturn
            parts.rawShortcutHeld = { false }
            let clock = TestClock()
            defer { clock.stop() }
            // ADR 0013 D410
            let preview = PreviewModel(clock: clock)
            preview.announce = { _ in }
            let history = HistoryModel()
            history.store = store
            let coordinator = TakeCoordinator(
                preview: preview, history: history, vocabulary: VocabularyModel(),
                settings: Settings(
                    locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            try await body(
                Rig(
                    coordinator: coordinator, history: history, preview: preview, store: store,
                    pastes: pastes, focusReturn: focusReturn, recognizer: recognizer))
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    @Test func pasteAgainPastesIntoTheReturnedFocusAndStoresTheReceipt() async throws {
        try await withRig { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            rig.history.reload()
            #expect(rig.history.missedTodayCount == 1)
            await rig.history.pasteAgain(take.id)
            #expect(rig.focusReturn.calls == 1)
            #expect(rig.pastes.texts.first == "Hello, world. ")
            #expect(rig.pastes.strokes == 1)
            let receipt = try #require(try rig.store.take(id: take.id)?.receipt)
            #expect(receipt.text == "Hello, world. ")
            #expect(receipt.appName == "Notes")
            #expect(rig.history.missedTodayCount == 0)
            #expect(rig.coordinator.canUndo)
            #expect(rig.preview.phase == .inserted)
        }
    }

    // ADR 0005 D254
    @Test func pasteAgainNeverAsksAnotherAppOnTheMainThread() async throws {
        let focus = FakeFocus()
        let notes = FrontApp(pid: 42, bundleID: "com.apple.Notes", name: "Notes")
        try await withRig(focus: focus, front: notes) { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            focus.asks.clear()
            #expect(await rig.coordinator.pasteAgain(take: take.id) == .pasted)
            #expect(rig.pastes.strokes == 1)
            #expect(focus.asks.all > 0)
            #expect(focus.asks.onMain == 0)
            #expect(focus.asks.onSwiftPool == 0)
        }
    }

    @Test func withoutTheFocusBackTheTextGoesOnTheClipboard() async throws {
        try await withRig(returnsFocus: false) { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            rig.history.reload()
            let outcome = await rig.coordinator.pasteAgain(take: take.id)
            #expect(outcome == .copied(focusReturned: false))
            #expect(rig.pastes.texts == ["Hello, world."])
            #expect(rig.pastes.strokes == 0)
            #expect(try rig.store.take(id: take.id)?.receipt == nil)
            #expect(rig.history.missedTodayCount == 1)
        }
    }

    @Test func aPasswordFieldGetsNothing() async throws {
        try await withRig(focus: SecureFocus()) { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            let outcome = await rig.coordinator.pasteAgain(take: take.id)
            #expect(outcome == .refused)
            #expect(rig.pastes.texts.isEmpty)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.preview.phase == .error(PreviewPhase.passwordFieldCaption))
        }
    }

    // ADR 0001 D61
    @Test func aTakeStartedWhileTheFocusReturnedKeepsThePill() async throws {
        try await withRig { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            rig.focusReturn.meanwhile = { [weak coordinator = rig.coordinator] in
                coordinator?.hotkeyEvent(.down)
            }
            let outcome = await rig.coordinator.pasteAgain(take: take.id)
            #expect(outcome == .copied(focusReturned: true))
            #expect(rig.pastes.texts == ["Hello, world."])
            #expect([.armed, .listening].contains(rig.preview.phase))
            rig.coordinator.hotkeyEvent(.escape)
        }
    }

    static let copiedBefore = PasteboardContents(items: [
        [PasteboardContents.stringType: Data("what was copied before".utf8)]
    ])

    // ADR 0005 D199
    @Test func aRejectedPasteAgainSaysItFailedAndCopiesNothing() async throws {
        try await withRig { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            let before = Self.copiedBefore
            _ = try rig.pastes.write(before)
            rig.pastes.rejectNextWrite()
            let outcome = await rig.coordinator.pasteAgain(take: take.id)
            #expect(outcome == .failed(PreviewPhase.notCopiedCaption))
            #expect(rig.pastes.contents() == before)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.preview.phase != .clipboardFallback)
            #expect(try rig.store.take(id: take.id)?.receipt == nil)
        }
    }

    // ADR 0005 D200
    @Test func aRejectedPasteAgainCopySaysItFailed() async throws {
        try await withRig(returnsFocus: false) { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            let before = Self.copiedBefore
            _ = try rig.pastes.write(before)
            rig.pastes.rejectNextWrite()
            let outcome = await rig.coordinator.pasteAgain(take: take.id)
            #expect(outcome == .failed(PreviewPhase.notCopiedCaption))
            #expect(rig.pastes.contents() == before)
            #expect(rig.preview.phase != .clipboardFallback)
        }
    }

    // ADR 0005 D201
    @Test func copyLastTakeCopiesAndARefusedOneSaysSo() async throws {
        try await withRig { rig in
            try rig.store.save(Self.record(), audioData: nil)
            rig.history.reload()
            rig.coordinator.copyLastTake()
            #expect(
                rig.pastes.contents()
                    == PasteboardContents(items: [
                        [PasteboardContents.stringType: Data("Hello, world.".utf8)]
                    ]))
            #expect(rig.preview.phase == .copied)

            let before = Self.copiedBefore
            _ = try rig.pastes.write(before)
            rig.pastes.rejectNextWrite()
            rig.coordinator.copyLastTake()
            #expect(rig.pastes.contents() == before)
            #expect(rig.preview.phase == .error(PreviewPhase.notCopiedCaption))
        }
    }

    // ADR 0005 D202
    @Test func aRejectedPasteEndsTheTakeOnAFailure() async throws {
        try await withRig { rig in
            let before = Self.copiedBefore
            _ = try rig.pastes.write(before)
            rig.pastes.rejectNextWrite()
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(await eventually { rig.preview.phase == .error(PreviewPhase.notCopiedCaption) })
            #expect(rig.pastes.contents() == before)
            #expect(rig.pastes.strokes == 0)
        }
    }

    @Test func anUnknownTakeFails() async throws {
        try await withRig { rig in
            let outcome = await rig.coordinator.pasteAgain(take: UUID())
            #expect(outcome == .failed("The take could not be found"))
            #expect(rig.focusReturn.calls == 0)
        }
    }
}

final class FakeFocusReturn: FocusReturning {
    private let returns: Bool
    private let count = Mutex(0)
    // ADR 0005 D203
    var meanwhile: () -> Void = {}

    init(returns: Bool) {
        self.returns = returns
    }

    var calls: Int { count.withLock { $0 } }

    func returnFocus() async -> Bool {
        count.withLock { $0 += 1 }
        meanwhile()
        return returns
    }
}

struct SecureFocus: FocusReading {
    func snapshot(locatingCaret: Bool) -> FocusSnapshot? {
        FocusSnapshot(pid: 42, role: "AXTextField", isEditable: true, isSecure: true, caret: 0)
    }
}
