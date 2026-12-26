import AppKit
import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0005 D185
@MainActor
@Suite(.serialized) struct LandingTakeTests {
    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let focus: MovableFocus
        let landing: FakeLanding
        let events: FakeCarryEvents
        let outline: FakeOutline
        let pastes: PasteLog
        let recognizer: FakeRecognizer
        let store: TakeStore
        let ownWindow: OwnWindowCover
        let front: FrontCover
        let accessibility: MovableAccessibility
        let panel: PanelKeys
        let fronts: AsyncStream<Void>.Continuation
        let pressNotes: PressNotes
    }

    final class PressNotes {
        var lines: [String] = []
        var onLine: (String) -> Void = { _ in }
    }

    final class OwnWindowCover {
        var covers = false
    }

    final class PanelKeys {
        var held = false
    }

    final class FrontCover {
        var app: FrontApp?

        init(_ app: FrontApp?) {
            self.app = app
        }
    }

    static let awaaz = FrontmostApp(bundleID: "com.razah.awaaz", name: "Awaaz", pid: getpid())

    static let pointer = CGPoint(x: 120, y: 340)

    static let app = FrontApp(pid: 42, bundleID: "com.example.ternpad", name: "Tern Pad")
    static let arc = FrontApp(pid: 42, bundleID: "company.thebrowser.Browser", name: "Arc")
    static let composer = BoxPrint(
        role: "AXTextArea", placeholder: "Write a message. @ people, # topics, / actions")
    static let field = LandingField(pid: 42, print: composer)

    func withRig(
        takes: [String] = ["hello there", "and again"],
        settings: AwaazCore.Settings = AwaazCore.Settings(
            locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
        front: FrontApp = LandingTakeTests.app, landingSettle: Duration = .milliseconds(1),
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-landing-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let defaults = TestDefaults()
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let pastes = PasteLog()
            let recognizer = FakeRecognizer(takes: takes)
            let focus = MovableFocus()
            let landing = FakeLanding()
            defer { landing.releaseChecks() }
            landing.onFocus = { [focus] field in
                focus.now = FocusSnapshot(
                    pid: field.pid, role: field.print.role, isEditable: true,
                    isSecure: field.isSecure, caret: 0)
            }
            let events = FakeCarryEvents()
            var parts = TakeCoordinator.Parts()
            parts.capture = FakeCapture()
            parts.recognizer = recognizer
            parts.otherAudio = FakeOtherAudio(playing: nil)
            parts.focus = focus
            let accessibility = MovableAccessibility()
            parts.accessibility = accessibility
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            parts.defaults = defaults
            parts.landing = landing
            let frontCover = FrontCover(front)
            parts.frontApp = { frontCover.app }
            parts.carryEvents = { events }
            let outline = FakeOutline()
            parts.carryOutline = { outline }
            parts.landingSettle = landingSettle
            // ADR 0013 D410
            parts.carryDuration = .seconds(3600)
            let ownWindow = OwnWindowCover()
            parts.pointer = { Self.pointer }
            parts.ownWindowCovers = { _ in ownWindow.covers }
            let panel = PanelKeys()
            parts.pressGivesWay = { panel.held }
            let pressNotes = PressNotes()
            parts.notePressRead = { line in
                pressNotes.lines.append(line)
                pressNotes.onLine(line)
            }
            let (frontStream, fronts) = AsyncStream<Void>.makeStream(
                bufferingPolicy: .bufferingNewest(1))
            parts.frontChanges = { frontStream }
            let clock = TestClock()
            defer { clock.stop() }
            // ADR 0013 D410
            let preview = PreviewModel(clock: clock)
            preview.announce = { _ in }
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(),
                vocabulary: VocabularyModel(), settings: settings, parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            try await body(
                Rig(
                    coordinator: coordinator, preview: preview, focus: focus, landing: landing,
                    events: events, outline: outline, pastes: pastes, recognizer: recognizer,
                    store: store,
                    ownWindow: ownWindow, front: frontCover, accessibility: accessibility,
                    panel: panel, fronts: fronts, pressNotes: pressNotes))
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    func take(_ rig: Rig, count: Int = 1) async {
        let fed = rig.recognizer.fed
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed >= fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
        #expect(await eventually { (try? rig.store.takes(limit: 10).count) == count })
    }

    static let savesAudio = AwaazCore.Settings(
        locale: Locale(identifier: "en_US"), saveAudio: true, learnFromFixes: false)

    private static func recordings(of rig: Rig) throws -> () -> Int {
        let scratch = StoreOpener.scratchDirectory(in: rig.store.directory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        return {
            let files = try? FileManager.default.contentsOfDirectory(
                at: scratch, includingPropertiesForKeys: nil)
            return (files ?? []).count { $0.pathExtension == "m4a" }
        }
    }

    // ADR 0013 D445
    @Test func aFinishedTakeRemovesItsAudioFile() async throws {
        try await withRig(settings: Self.savesAudio) { rig in
            let recordings = try Self.recordings(of: rig)
            #expect(recordings() == 0)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            #expect(recordings() == 1)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(recordings() == 0)
        }
    }

    // ADR 0013 D445
    @Test func escapeRemovesTheTakesAudioFile() async throws {
        try await withRig(settings: Self.savesAudio) { rig in
            let recordings = try Self.recordings(of: rig)
            #expect(recordings() == 0)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            #expect(recordings() == 1)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(await eventually { recordings() == 0 })
            let stored = try rig.store.takes(limit: 10)
            #expect(stored.isEmpty)
        }
    }

    // ADR 0013 D445
    @Test func escapeKeepsTheAudioFileUntilTheCaptureReturns() async throws {
        try await withRig(settings: Self.savesAudio) { rig in
            let recordings = try Self.recordings(of: rig)
            defer { rig.recognizer.releaseFeed() }
            let fed = rig.recognizer.fed
            rig.recognizer.holdFeed(number: fed + 10)
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.feedHeld })
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            await take(rig)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(
                recordings() == 1, "the cancelled take's file is kept while its capture task runs")
            rig.recognizer.releaseFeed()
            #expect(await eventually { recordings() == 0 })
            let stored = try rig.store.takes(limit: 10)
            #expect(stored.count == 1)
        }
    }

    // ADR 0013 D430
    @Test func aTakesCoordinatorAndStoreAreGoneWhenItsTestEnds() async throws {
        var leftovers: Leftovers?
        try await withRig { rig in
            leftovers = Leftovers(rig.coordinator, rig.store)
            await take(rig)
        }
        #expect(leftovers?.gone == true, "outlived the test: \(String(describing: leftovers))")
    }

    // ADR 0006 D46
    @Test func aPressWhileAwaazsPanelHoldsTheKeysReadsTheFieldOnceTheyAreBack() async throws {
        try await withRig { rig in
            rig.panel.held = true
            rig.accessibility.text = FocusedText(
                selection: "make it shorter", value: "make it shorter")
            let asked = rig.focus.asks.all
            var askedBeforeGivingWay: Int?
            rig.coordinator.dictating = { [focus = rig.focus, panel = rig.panel] edge in
                guard case .began = edge else { return }
                askedBeforeGivingWay = focus.asks.all - asked
                panel.held = false
            }
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.landing.asks.all > 0 })
            rig.focus.now = FocusSnapshot(
                pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)
            rig.landing.focusChanged()
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(askedBeforeGivingWay == 0, "nothing is read while the panel holds the keys")
            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.mode == .rewrite(selection: "make it shorter"))
            #expect(stored.appBundleID == "com.apple.Notes")
            #expect(stored.windowTitle == "Untitled")
            #expect(rig.pastes.strokes == 1)
        }
    }

    // ADR 0006 D46
    @Test func aPressWhileAwaazIsStillInFrontReadsTheAppThatComesBack() async throws {
        try await withRig { rig in
            rig.panel.held = true
            rig.accessibility.front = Self.awaaz
            rig.accessibility.text = FocusedText(
                selection: "make it shorter", value: "make it shorter")
            rig.coordinator.dictating = { [panel = rig.panel] edge in
                guard case .began = edge else { return }
                panel.held = false
            }
            let fed = rig.recognizer.fed
            let asked = rig.landing.asks.all
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            #expect(rig.landing.asks.all == asked, "nothing waits on Awaaz's own focus")
            rig.accessibility.front = FrontmostApp(
                bundleID: "com.apple.Notes", name: "Notes", pid: 42)
            rig.focus.now = FocusSnapshot(
                pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)
            rig.fronts.yield()
            #expect(await eventually { rig.landing.asks.all > asked })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.mode == .rewrite(selection: "make it shorter"))
            #expect(stored.appBundleID == "com.apple.Notes")
            #expect(stored.windowTitle == "Untitled")
            #expect(rig.pastes.strokes == 1)
        }
    }

    // ADR 0006 D49
    @Test func escapeWhileThePressWaitsForTheKeysStopsItsReads() async throws {
        try await withRig { rig in
            rig.panel.held = true
            let asked = rig.focus.asks.all
            rig.coordinator.hotkeyEvent(.down)
            #expect(
                await eventually {
                    rig.pressNotes.lines.contains { $0.hasPrefix("front app 42") }
                        && rig.focus.asks.all > asked
                })
            let focusAsks = rig.focus.asks.all
            let reads = rig.accessibility.reads
            rig.coordinator.hotkeyEvent(.escape)
            #expect(
                await eventually {
                    rig.pressNotes.lines.contains("press read stopped, the take is over")
                })
            #expect(!rig.coordinator.hasTakeInFlight)
            #expect(rig.focus.asks.all == focusAsks, "no focus read after Escape")
            #expect(rig.accessibility.reads == reads, "no context read after Escape")
            #expect(
                !rig.pressNotes.lines.contains {
                    $0.hasPrefix("keys back") || $0.hasPrefix("read:")
                })
            let stored = try rig.store.takes(limit: 10)
            #expect(stored.isEmpty)
        }
    }

    // ADR 0006 D49
    @Test func aScreenReadNotYetStartedNeverRunsAfterEscape() async throws {
        try await withRig { rig in
            rig.panel.held = true
            rig.focus.now = FocusSnapshot(
                pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)
            var readsAtEscape: [String]?
            rig.pressNotes.onLine = {
                [weak coordinator = rig.coordinator, accessibility = rig.accessibility] line in
                guard line.hasPrefix("read:"), readsAtEscape == nil else { return }
                readsAtEscape = accessibility.reads
                coordinator?.hotkeyEvent(.escape)
            }
            rig.coordinator.hotkeyEvent(.down)
            #expect(
                await eventually {
                    rig.pressNotes.lines.contains("screen read stopped, the take is over")
                })
            #expect(!rig.coordinator.hasTakeInFlight)
            let atEscape = try #require(readsAtEscape)
            #expect(rig.accessibility.reads == atEscape, "nothing is read after Escape")
            #expect(!atEscape.contains("windowText"))
            let stored = try rig.store.takes(limit: 10)
            #expect(stored.isEmpty)
        }
    }

    // ADR 0005 D186
    @Test func theReceiptNamesTheAppInFrontAtThePaste() async throws {
        try await withRig { rig in
            rig.focus.now = FocusSnapshot(
                pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            let receipt = try #require(try rig.store.takes(limit: 1).first?.receipt)
            #expect(receipt.bundleID == Self.app.bundleID)
            #expect(receipt.appName == Self.app.name)
        }
    }

    static let located = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 9,
        frame: CGRect(x: 100, y: 200, width: 400, height: 300),
        caretFrame: CGRect(x: 180, y: 420, width: 2, height: 20))
    static let caretPoint = CGPoint(x: 181, y: 430)

    // ADR 0005 D46
    @Test func theMicrophoneNeverWaitsForTheCaretsPlaceOnScreen() async throws {
        try await withRig { rig in
            rig.focus.now = Self.located
            let caret = Gate()
            rig.focus.caretGate = caret
            defer { caret.release() }
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            #expect(rig.focus.caretAsks.all == 0, "the press asked where the caret is")
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { caret.isHolding })
            #expect(rig.pastes.strokes == 0)
            caret.release()
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.pastes.strokes == 1)
            #expect(rig.preview.dispatchTarget == Self.caretPoint)
        }
    }

    // ADR 0005 D46
    @Test func aLandedTakeLeavesTowardTheCaret() async throws {
        try await withRig { rig in
            rig.landing.pointed = Self.field
            rig.landing.onFocus = { [focus = rig.focus, located = Self.located] _ in
                focus.now = located
            }
            await take(rig)
            #expect(rig.preview.phase == .landed(.pointed))
            #expect(rig.preview.dispatchTarget == Self.caretPoint)
        }
    }

    // ADR 0005 D46
    @Test func aDroppedTakeLeavesTowardTheCaret() async throws {
        try await withRig { rig in
            await take(rig)
            #expect(rig.preview.phase == .carrying)
            rig.focus.now = Self.located
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.preview.dispatchTarget == Self.caretPoint)
        }
    }

    @Test func aTakeLandsInTheFieldUnderThePointer() async throws {
        try await withRig { rig in
            rig.landing.pointed = Self.field
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.landing.focusRequests == 1)
            #expect(rig.preview.phase == .landed(.pointed))
            let stored = try rig.store.takes(limit: 1).first
            #expect(stored?.landing == .pointed)
        }
    }

    @Test func landingInAnotherAppNeverAsksItOnTheMainThread() async throws {
        try await withRig { rig in
            rig.landing.pointed = Self.field
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.focus.asks.clear()
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.preview.phase == .landed(.pointed))
            #expect(rig.focus.asks.all > 0)
            #expect(rig.focus.asks.onMain == 0)
            #expect(rig.focus.asks.onSwiftPool == 0)
            #expect(rig.landing.asks.all > 0)
            #expect(rig.landing.asks.onMain == 0)
            #expect(rig.landing.asks.onSwiftPool == 0)
        }
    }

    @Test func anEscapeWhileTheFieldIsReadDeliversNothing() async throws {
        try await withRig { rig in
            rig.focus.now = FakeFocus.field
            let gate = Gate()
            rig.focus.gate = gate
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { gate.isHolding })
            rig.coordinator.hotkeyEvent(.escape)
            gate.release()
            // ADR 0005 D254
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.pastes.texts.allSatisfy { !$0.contains("hello there") })
        }
    }

    @Test func anEscapeWhileTheFieldIsReadLandsNothing() async throws {
        try await withRig { rig in
            rig.landing.pointed = Self.field
            let gate = Gate()
            rig.focus.gate = gate
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { gate.isHolding })
            rig.coordinator.hotkeyEvent(.escape)
            gate.release()
            rig.focus.now = FakeFocus.field
            // ADR 0005 D254
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.landing.focusRequests == 0)
        }
    }

    // ADR 0001 D50
    @Test func anEscapeWhileTheFieldIsReadLeavesTheCarriedTakeCarried() async throws {
        try await withRig { rig in
            await take(rig)
            #expect(rig.preview.phase == .carrying)
            rig.focus.now = FakeFocus.field
            let gate = Gate()
            rig.focus.gate = gate
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { gate.isHolding })
            rig.coordinator.hotkeyEvent(.escape)
            gate.release()
            try #require(await eventually { rig.preview.phase == .carrying })
            #expect(rig.events.isListening)
            #expect(rig.outline.isShowing)
            #expect(rig.pastes.strokes == 0)
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.pastes.texts.last?.contains("hello there") == true)
            #expect(rig.pastes.texts.last?.contains("and again") == false)
        }
    }

    @Test func awaazComingForwardWhileATakesFieldIsReadCopiesTheTake() async throws {
        try await withRig { rig in
            rig.focus.now = FakeFocus.field
            let gate = Gate()
            rig.focus.gate = gate
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { gate.isHolding })
            rig.front.app = nil
            rig.accessibility.front = Self.awaaz
            gate.release()
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.contains { $0.contains("hello there") })
            #expect(rig.accessibility.ownAsksOffMain == 0)
        }
    }

    @Test func awaazComingForwardDuringADropsReadIsNeverAskedOffTheMainThread() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            let gate = Gate()
            rig.focus.gate = gate
            rig.events.click()
            let held = await eventually { gate.isHolding }
            #expect(held)
            rig.front.app = nil
            rig.accessibility.front = Self.awaaz
            rig.focus.now = nil
            gate.release()
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.accessibility.ownAsksOffMain == 0)
        }
    }

    @Test func aDropIntoAnotherAppNeverAsksItOnTheMainThread() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.focus.asks.clear()
            rig.landing.asks.clear()
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.focus.asks.all > 0)
            #expect(rig.focus.asks.onMain == 0)
            #expect(rig.focus.asks.onSwiftPool == 0)
            #expect(rig.landing.asks.onMain == 0)
            #expect(rig.landing.asks.onSwiftPool == 0)
        }
    }

    // ADR 0005 D187
    @Test func thePointerIsReadOnceAndLookedUpThere() async throws {
        try await withRig { rig in
            rig.landing.pointed = Self.field
            await take(rig)
            #expect(rig.landing.pointedAt == [Self.pointer])
        }
    }

    // ADR 0005 D188
    @Test func aPointerOnAwaazsOwnWindowIsNeverHitTested() async throws {
        try await withRig { rig in
            rig.ownWindow.covers = true
            rig.landing.pointed = Self.field
            await take(rig)
            #expect(rig.landing.pointedAt.isEmpty)
            #expect(rig.landing.focusRequests == 0)
            #expect(rig.pastes.strokes == 0)
        }
    }

    @Test func aClickOnAwaazsOwnWindowDropsNothing() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.ownWindow.covers = true
            rig.events.click()
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.events.isListening)
        }
    }

    @Test func offThePointerIsNotUsed() async throws {
        var settings = AwaazCore.Settings(locale: Locale(identifier: "en_US"), saveAudio: false)
        settings.landsWherePointed = false
        settings.carriesToClick = false
        try await withRig(settings: settings) { rig in
            rig.landing.pointed = Self.field
            await take(rig)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.count == 1)
            #expect(rig.preview.phase == .clipboardFallback)
        }
    }

    // ADR 0005 D189
    @Test(arguments: [false, true])
    func aRejectedCopyEndsTheTakeOnAFailure(carries: Bool) async throws {
        var settings = AwaazCore.Settings(
            locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false)
        settings.carriesToClick = carries
        try await withRig(settings: settings) { rig in
            let before = PasteboardContents(items: [
                [PasteboardContents.stringType: Data("what was copied before".utf8)]
            ])
            _ = try rig.pastes.write(before)
            rig.pastes.rejectNextWrite()
            await take(rig)
            #expect(
                await eventually { rig.preview.phase == .error(PreviewPhase.notCopiedCaption) })
            #expect(rig.pastes.contents() == before)
            #expect(rig.pastes.strokes == 0)
            #expect(!rig.events.isListening)
        }
    }

    @Test func aTakeLandsInTheAppsUsualBox() async throws {
        try await withRig { rig in
            for _ in 0..<BoxMemory.trustedAfter {
                rig.coordinator.boxes.record(
                    Self.composer, app: Self.app.bundleID!, name: "Tern Pad")
            }
            rig.landing.remembered = Self.field
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.preview.phase == .landed(.remembered(app: "Tern Pad")))
        }
    }

    @Test func aBoxPastedIntoTwiceIsNotUsedYet() async throws {
        var settings = AwaazCore.Settings(locale: Locale(identifier: "en_US"), saveAudio: false)
        settings.carriesToClick = false
        try await withRig(settings: settings) { rig in
            for _ in 0..<(BoxMemory.trustedAfter - 1) {
                rig.coordinator.boxes.record(
                    Self.composer, app: Self.app.bundleID!, name: "Tern Pad")
            }
            rig.landing.remembered = Self.field
            await take(rig)
            #expect(rig.pastes.strokes == 0)
        }
    }

    @Test func aPasswordFieldUnderThePointerGetsNothing() async throws {
        try await withRig { rig in
            rig.landing.pointed = LandingField(
                pid: 42, print: BoxPrint(role: "AXTextField", subrole: "AXSecureTextField"),
                isSecure: true)
            await take(rig)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.isEmpty)
            #expect(rig.landing.focusRequests == 0)
        }
    }

    @Test func aFieldThatNeverTakesTheFocusFallsThrough() async throws {
        var settings = AwaazCore.Settings(locale: Locale(identifier: "en_US"), saveAudio: false)
        settings.carriesToClick = false
        try await withRig(settings: settings) { rig in
            rig.landing.pointed = Self.field
            rig.landing.onFocus = nil
            await take(rig)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.count == 1)
        }
    }

    @Test func aFieldWhoseFocusMovesLateLandsWhenTheAppSaysSo() async throws {
        try await withRig(landingSettle: .seconds(10)) { rig in
            rig.landing.pointed = Self.field
            rig.landing.onFocus = nil
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= 10 })
            rig.coordinator.hotkeyEvent(.up)
            try #require(await eventually { rig.landing.focusRequests == 1 })
            rig.focus.now = FocusSnapshot(
                pid: 42, role: Self.composer.role, isEditable: true, isSecure: false, caret: 0)
            rig.landing.focusChanged()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            let stored = try rig.store.takes(limit: 1).first
            #expect(stored?.landing == .pointed)
        }
    }

    @Test func aCarriedTakeDropsIntoTheNextClickedField() async throws {
        try await withRig { rig in
            await take(rig)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts == ["hello there"])
            #expect(rig.preview.phase == .carrying)
            #expect(rig.events.isListening)
            #expect(rig.outline.isShowing)
            rig.events.click()
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.events.isListening)
            rig.focus.now = FakeFocus.field
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.preview.phase == .landed(.dropped(app: "Tern Pad")))
            #expect(!rig.events.isListening)
            #expect(!rig.outline.isShowing)
            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.receipt != nil, "a dropped take is no longer a miss")
            #expect(stored.landing == .dropped(app: "Tern Pad"))
        }
    }

    // ADR 0005 D190
    @Test func aClickOffEveryFieldDropsNothingIntoTheOldFocus() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.landing.clickInField = false
            rig.events.click()
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.events.isListening)
        }
    }

    @Test func twoQuickClicksPasteOnce() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.events.click()
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes >= 1 })
            #expect(!rig.events.isListening, "the carry is over, so no click can paste again")
            #expect(rig.pastes.strokes == 1)
        }
    }

    // ADR 0005 D191
    @Test func aClickWhoseFocusArrivesLateStillDrops() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.landing.focusArrivesOnCheck = 2
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.preview.phase == .landed(.dropped(app: "Tern Pad")))
        }
    }

    // ADR 0005 D192
    @Test func aClickWhileTheLastIsCheckedIsKept() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            let box = CGPoint(x: 300, y: 500)
            rig.landing.fieldAt = box
            rig.landing.holdChecks()
            rig.events.click(at: CGPoint(x: 5, y: 5))
            #expect(await eventually { rig.landing.clickChecks >= 1 })
            rig.events.click(at: box)
            rig.landing.releaseChecks()
            #expect(await eventually { rig.pastes.strokes == 1 })
        }
    }

    // ADR 0005 D193
    @Test func aPasteByHandEndsTheCarry() async throws {
        try await withRig { rig in
            await take(rig)
            rig.events.paste()
            #expect(!rig.events.isListening)
            #expect(!rig.outline.isShowing)
            #expect(rig.preview.phase == .idle)
            rig.focus.now = FakeFocus.field
            rig.events.click()
            #expect(rig.landing.clickChecks == 0, "a carry that ended hears no click")
            #expect(rig.pastes.strokes == 0)
        }
    }

    @Test func aMissSaysSoAndKeepsCarrying() async throws {
        try await withRig { rig in
            await take(rig)
            rig.landing.clickInField = false
            rig.events.click()
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.events.isListening)
            #expect(rig.outline.isShowing)
            rig.landing.clickInField = true
            rig.focus.now = FakeFocus.field
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.preview.phase == .landed(.dropped(app: "Tern Pad")))
        }
    }

    @Test func doneLeavesTheTakeOnTheClipboard() async throws {
        try await withRig { rig in
            await take(rig)
            rig.preview.carryDone?()
            #expect(rig.preview.phase == .leftOnClipboard)
            #expect(!rig.events.isListening)
            #expect(!rig.outline.isShowing)
            #expect(rig.pastes.strokes == 0)
        }
    }

    // ADR 0005 D194
    @Test func theCardStandsAsideAndItsDoneEndsTheCarry() async throws {
        try await withRig { rig in
            let panel = PreviewPanel(model: rig.preview)
            defer { panel.orderOut(nil) }
            let offScreen = CGRect(origin: CGPoint(x: -30_000, y: -30_000), size: panel.frame.size)
            panel.fixedFrame = offScreen
            var pointer = CGPoint(x: -60_000, y: -60_000)
            panel.pointer = { pointer }
            await take(rig)
            @MainActor func cardFrame() -> CGRect {
                let size = rig.preview.contentSize
                return CGRect(
                    x: (panel.frame.width - size.width) / 2,
                    y: panel.frame.height - PreviewPanel.inset - size.height,
                    width: size.width, height: size.height)
            }
            #expect(
                await eventually {
                    panel.isVisible && cardFrame().contains(rig.preview.carryDoneFrame)
                })
            #expect(NSScreen.screens.allSatisfy { !$0.frame.intersects(panel.frame) })
            let done = rig.preview.carryDoneFrame
            @MainActor func onScreen(_ point: CGPoint) -> CGPoint {
                CGPoint(x: panel.frame.minX + point.x, y: panel.frame.maxY - point.y)
            }
            let onCard = onScreen(CGPoint(x: cardFrame().minX + 40, y: done.midY))
            pointer = onCard
            panel.updateAside()
            #expect(panel.ignoresMouseEvents)
            #expect(rig.preview.standsAside)
            pointer = onScreen(CGPoint(x: done.midX, y: done.midY))
            panel.updateAside()
            #expect(!panel.ignoresMouseEvents)
            #expect(!rig.preview.standsAside)
            let down = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown,
                    location: CGPoint(x: done.midX, y: panel.frame.height - done.midY),
                    modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            panel.sendEvent(down)
            #expect(rig.preview.phase == .leftOnClipboard)
            #expect(!rig.events.isListening)
            #expect(rig.pastes.strokes == 0)
            #expect(await eventually { !panel.ignoresMouseEvents })
        }
    }

    // ADR 0005 D195
    @Test func aCheckOvertakenByANewerClickDoesNotPaste() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            let box = CGPoint(x: 300, y: 500)
            rig.landing.fieldAt = box
            rig.landing.holdChecks()
            rig.events.click(at: box)
            #expect(await eventually { rig.landing.clickChecks >= 1 })
            rig.events.click(at: CGPoint(x: 5, y: 5))
            rig.landing.releaseChecks()
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.events.isListening)
        }
    }

    // ADR 0005 D196
    @Test func aCheckFromAReplacedCarryDoesNotPaste() async throws {
        try await withRig { rig in
            await take(rig)
            rig.landing.holdChecks()
            rig.events.click()
            #expect(await eventually { rig.landing.clickChecks >= 1 })
            let staleCheck = try #require(rig.coordinator.carryCheck)
            await take(rig, count: 2)
            #expect(rig.events.isListening)
            rig.focus.now = FakeFocus.field
            rig.landing.releaseChecks()
            await staleCheck.value
            #expect(rig.pastes.strokes == 0, "the old click is not the new carry's")
            #expect(rig.events.isListening)
            #expect(rig.outline.isShowing)
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.pastes.texts.contains { $0.contains("hello there and again") })
        }
    }

    @Test func turningCarryOffEndsItAndSaysSo() async throws {
        try await withRig { rig in
            await take(rig)
            rig.coordinator.settings.carriesToClick = false
            #expect(!rig.events.isListening)
            #expect(rig.preview.phase == .leftOnClipboard)
        }
    }

    @Test func escapeLeavesACarriedTakeOnTheClipboard() async throws {
        try await withRig { rig in
            await take(rig)
            rig.events.escape()
            #expect(rig.preview.phase == .leftOnClipboard)
            #expect(!rig.events.isListening)
            #expect(!rig.outline.isShowing)
            #expect(rig.pastes.strokes == 0)
        }
    }

    @Test func aTakeSaidWhileCarryingJoinsTheCarry() async throws {
        try await withRig { rig in
            await take(rig)
            await take(rig, count: 2)
            #expect(rig.events.isListening)
            #expect(rig.pastes.texts.last == "hello there and again")
            rig.focus.now = FakeFocus.field
            rig.events.click()
            #expect(await eventually { rig.pastes.strokes == 1 })
            #expect(rig.pastes.texts.contains { $0.contains("hello there and again") })
            let takes = try rig.store.takes(limit: 10)
            #expect(takes.allSatisfy { $0.receipt != nil }, "neither take is a miss")
        }
    }

    @Test func aTakeThatLandsTakesTheCarriedWordsWithIt() async throws {
        try await withRig { rig in
            await take(rig)
            #expect(rig.events.isListening)
            rig.landing.pointed = Self.field
            await take(rig, count: 2)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.pastes.texts.contains { $0.contains("hello there and again") })
            #expect(!rig.events.isListening)
            let takes = try rig.store.takes(limit: 10)
            #expect(takes.allSatisfy { $0.receipt != nil })
        }
    }

    @Test func anEscapedTakeLeavesTheCarryRunning() async throws {
        try await withRig { rig in
            await take(rig)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.escape)
            #expect(
                await eventually {
                    !rig.coordinator.hasTakeInFlight && rig.preview.phase == .carrying
                })
            #expect(rig.events.isListening)
            #expect(rig.preview.phase == .carrying, "the pill says the carry goes on")
        }
    }

    @Test func inABrowserABoxIsLearnedForTheSite() async throws {
        try await withRig(front: Self.arc) { rig in
            rig.focus.now = FakeFocus.field
            rig.landing.focused = Self.composer
            rig.landing.page = "app.slack.com"
            await take(rig)
            #expect(
                await eventually {
                    rig.coordinator.boxes.memory.boxes["company.thebrowser.Browser#app.slack.com"]
                        != nil
                })
            #expect(rig.coordinator.boxes.memory.boxes["company.thebrowser.Browser"] == nil)
            #expect(
                rig.coordinator.boxes.memory.names["company.thebrowser.Browser#app.slack.com"]
                    == "slack.com")
        }
    }

    // ADR 0005 D13
    @Test func inAChromiumBrowserOffTheListABoxIsLearnedForTheSite() async throws {
        let bundles = try AppBundles()
        defer { bundles.remove() }
        let ember = try bundles.installChromium("Ember", id: "com.example.ember")
        let front = FrontApp(pid: 42, bundleID: "com.example.ember", name: "Ember", url: ember)
        try await withRig(front: front) { rig in
            rig.focus.now = FakeFocus.field
            rig.landing.focused = Self.composer
            rig.landing.page = "app.slack.com"
            await take(rig)
            #expect(
                await eventually {
                    rig.coordinator.boxes.memory.boxes["com.example.ember#app.slack.com"] != nil
                })
            #expect(rig.coordinator.boxes.memory.boxes["com.example.ember"] == nil)
        }
    }

    @Test func aBoxLearnedOnOneSiteIsNotUsedOnAnother() async throws {
        var settings = AwaazCore.Settings(locale: Locale(identifier: "en_US"), saveAudio: false)
        settings.carriesToClick = false
        try await withRig(settings: settings, front: Self.arc) { rig in
            for _ in 0..<BoxMemory.trustedAfter {
                rig.coordinator.boxes.record(
                    Self.composer, app: "company.thebrowser.Browser#app.slack.com",
                    name: "slack.com")
            }
            rig.landing.remembered = Self.field
            rig.landing.page = "chatgpt.com"
            await take(rig)
            #expect(rig.pastes.strokes == 0)
        }
    }

    @Test func aBrowserPageWithNoSiteLearnsNothing() async throws {
        try await withRig(front: Self.arc) { rig in
            rig.focus.now = FakeFocus.field
            rig.landing.focused = Self.composer
            await take(rig)
            let learning = try #require(rig.coordinator.boxLearning)
            await learning.value
            #expect(rig.coordinator.boxes.memory.boxes.isEmpty)
        }
    }

    @Test func aPasteTeachesItsBox() async throws {
        try await withRig { rig in
            rig.focus.now = FakeFocus.field
            rig.landing.focused = Self.composer
            await take(rig)
            #expect(rig.pastes.strokes == 1)
            #expect(
                await eventually {
                    rig.coordinator.boxes.memory.boxes[Self.app.bundleID!]?.first?.pastes == 1
                })
        }
    }
}

// ADR 0005 D197
@MainActor
@Suite struct BrowserBoxTests {
    @Test func aSiteNameDropsItsWwwAndApp() {
        #expect(BoxesModel.siteName("app.slack.com") == "slack.com")
        #expect(BoxesModel.siteName("www.notion.so") == "notion.so")
        #expect(BoxesModel.siteName("chatgpt.com") == "chatgpt.com")
    }

    @Test func aSitesKeyKeepsItsBrowser() {
        let key = BoxesModel.key(bundleID: "company.thebrowser.Browser", site: "app.slack.com")
        #expect(BoxesModel.bundleID(ofKey: key) == "company.thebrowser.Browser")
        #expect(Browsers.contains("company.thebrowser.Browser"))
        #expect(!Browsers.contains("com.example.ternpad"))
    }

    // ADR 0005 D13
    @Test(arguments: [
        "company.thebrowser.dia", "org.chromium.Chromium", "com.google.Chrome", "com.apple.Safari",
    ])
    func everyListedBrowserKeepsEveryTabPlaying(bundleID: String) {
        #expect(Browsers.contains(bundleID + ".helper"))
        #expect(NeverMuteList.note(for: bundleID, installed: true, isBrowser: false) != nil)
    }

    // ADR 0003 D3
    @Test func aChromiumBrowserOffTheListGetsTheNeverMuteNote() async throws {
        let bundles = try AppBundles()
        defer { bundles.remove() }
        let ember = try bundles.installChromium("Ember", id: "com.example.ember")
        try bundles.install("Chatterbox", id: "com.example.chatterbox")
        let urls = ["com.example.ember": ember]
        let found = await NeverMuteList.browsers(
            among: ["com.example.ember", "com.example.chatterbox"]) { urls[$0] }
        #expect(found == ["com.example.ember"])
        #expect(
            NeverMuteList.note(for: "com.example.ember", installed: true, isBrowser: true) != nil)
        #expect(
            NeverMuteList.note(for: "com.example.chatterbox", installed: true, isBrowser: false)
                == nil)
    }

    @Test func aTerminalNeverLearnsEvenUnderAKey() {
        #expect(BoxesModel.neverLearns("com.apple.Terminal"))
        #expect(BoxesModel.neverLearns("com.microsoft.VSCode"))
        #expect(!BoxesModel.neverLearns("company.thebrowser.Browser#app.slack.com"))
    }
}

// ADR 0005 D198
@MainActor
@Suite struct BoxStorageTests {
    static let note = BoxPrint(role: "AXTextArea", placeholder: "Write a note")

    // ADR 0007 D116
    @Test func boxesMoveOutOfPreferencesIntoTheStoreOnce() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-box-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = TestDefaults()

        var legacy = BoxMemory()
        legacy.record(Self.note, app: "com.example.quill", name: "Quill", at: .now)
        let kept = try JSONEncoder().encode(legacy)
        defaults.set(kept, forKey: BoxMemory.legacyDefaultsKey)

        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let model = BoxesModel(defaults: defaults)
        model.record(Self.note, app: "com.example.parley", name: "Parley")
        model.store = store
        #expect(model.memory.names["com.example.quill"] == "Quill")
        #expect(model.memory.names["com.example.parley"] == "Parley")

        model.forget("com.example.quill")
        defaults.set(kept, forKey: BoxMemory.legacyDefaultsKey)
        let reopened = BoxesModel(defaults: defaults)
        reopened.store = store
        #expect(reopened.memory.boxes["com.example.quill"] == nil)
        #expect(reopened.memory.boxes["com.example.parley"]?.count == 1)
    }
}
