import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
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

    // MARK: The rule

    @Test func aTakeWithoutAReceiptDidNotLand() {
        #expect(MissedTake.didNotLand(Self.record()))
        #expect(HistoryRow(Self.record()).didNotLand)
    }

    @Test func aPastedTakeLanded() {
        #expect(!MissedTake.didNotLand(Self.record(receipt: Self.receipt)))
        #expect(!HistoryRow(Self.record(receipt: Self.receipt)).didNotLand)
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

    @Test func theCountIsTheDaysMisses() {
        let calendar = Calendar(identifier: .gregorian)
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let dayBefore = day.addingTimeInterval(-86_400)
        let rows = [
            Self.record(startedAt: day),
            Self.record(startedAt: day.addingTimeInterval(60)),
            Self.record(receipt: Self.receipt, startedAt: day),
            Self.record(startedAt: dayBefore),
        ].map(HistoryRow.init)
        #expect(MissedTake.count(in: rows, on: day, calendar: calendar) == 2)
        #expect(MissedTake.count(in: rows, on: dayBefore, calendar: calendar) == 1)
    }

    // MARK: Paste again's outcome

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

    // MARK: The history model

    func withHistory(_ body: (HistoryModel, TakeStore) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-missed-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let history = HistoryModel(profiles: ProfilesModel())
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
            // The chip in force stays, at 0, so the person sees the list emptied.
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

    // MARK: The coordinator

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
        returnsFocus: Bool = true, focus: any FocusReading = FakeFocus(),
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-paste-again-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let pastes = PasteLog()
        let focusReturn = FakeFocusReturn(returns: returnsFocus)
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        // Never the Mac's own audio: muting is on by default.
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.capture = FakeCapture()
        let recognizer = FakeRecognizer(live: "hello world")
        parts.recognizer = recognizer
        parts.focus = focus
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.focusReturn = focusReturn
        parts.rawShortcutHeld = { false }
        let preview = PreviewModel()
        let profiles = ProfilesModel()
        let history = HistoryModel(profiles: profiles)
        history.store = store
        let coordinator = TakeCoordinator(
            preview: preview, history: history, vocabulary: VocabularyModel(),
            profiles: profiles,
            settings: Settings(
                locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
            parts: parts)
        coordinator.store = store
        try await body(
            Rig(
                coordinator: coordinator, history: history, preview: preview, store: store,
                pastes: pastes, focusReturn: focusReturn, recognizer: recognizer))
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

    /// A press while the focus was coming back: the copy still happens, the pill stays the
    /// new take's.
    @Test func aTakeStartedWhileTheFocusReturnedKeepsThePill() async throws {
        try await withRig { rig in
            let take = Self.record()
            try rig.store.save(take, audioData: nil)
            rig.focusReturn.meanwhile = { rig.coordinator.hotkeyEvent(.down) }
            let outcome = await rig.coordinator.pasteAgain(take: take.id)
            #expect(outcome == .copied(focusReturned: true))
            #expect(rig.pastes.texts == ["Hello, world."])
            // The new take's own pill: armed, or listening once its hold has passed.
            #expect([.armed, .listening].contains(rig.preview.phase))
            rig.coordinator.hotkeyEvent(.escape)
        }
    }

    /// What the person had copied before a take, plain text with no markers.
    static let copiedBefore = PasteboardContents(items: [
        [PasteboardContents.stringType: Data("what was copied before".utf8)]
    ])

    /// A paste the pasteboard refused leaves what was on it, put back by the paster, alone:
    /// no copy clears it again and nothing says the text was copied.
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

    /// Without the focus back, a copy the pasteboard refused says so and leaves what was copied
    /// before on the clipboard.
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

    /// Copy Last Take is an ordinary copy, through the paster, so a refused one puts back what
    /// was copied before and says it could not copy instead of Copied.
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

    /// A take whose paste the pasteboard refused ends on a failure, not on Copied: the clipboard
    /// holds what it held before, not the take.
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

/// A focus return that answers `returns` and counts how often it was asked.
final class FakeFocusReturn: FocusReturning {
    private let returns: Bool
    private let count = Mutex(0)
    /// Runs while the focus is on its way back, as a hotkey press in that wait would.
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

/// The focus on a password field in pid 42.
struct SecureFocus: FocusReading {
    func snapshot() -> FocusSnapshot? {
        FocusSnapshot(pid: 42, role: "AXTextField", isEditable: true, isSecure: true, caret: 0)
    }
}
