import AppKit
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

/// Smart landing: with nothing focused at release, a take lands under the pointer, in the
/// app's usual box, or waits for a click; a password field gets nothing.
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
    }

    /// Whether awaaz's own window is under the pointer, as a test sets it.
    final class OwnWindowCover {
        var covers = false
    }

    /// Where the rig's pointer is.
    static let pointer = CGPoint(x: 120, y: 340)

    static let app = FrontApp(pid: 42, bundleID: "com.example.ternpad", name: "Tern Pad")
    static let arc = FrontApp(pid: 42, bundleID: "company.thebrowser.Browser", name: "Arc")
    static let composer = BoxPrint(
        role: "AXTextArea", placeholder: "Write a message. @ people, # topics, / actions")
    static let field = LandingField(pid: 42, print: composer)

    private func withRig(
        settings: AwaazCore.Settings = AwaazCore.Settings(
            locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
        front: FrontApp = LandingTakeTests.app,
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-landing-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let pastes = PasteLog()
        let recognizer = FakeRecognizer(takes: ["hello there", "and again"])
        let focus = MovableFocus()
        let landing = FakeLanding()
        // A focus request moves the app's focus into the field, as an app that takes it does.
        landing.onFocus = { [focus] field in
            focus.now = FocusSnapshot(
                pid: field.pid, role: field.print.role, isEditable: true,
                isSecure: field.isSecure, caret: 0)
        }
        let events = FakeCarryEvents()
        var parts = TakeCoordinator.Parts()
        parts.capture = FakeCapture()
        parts.recognizer = recognizer
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.focus = focus
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.rawShortcutHeld = { false }
        parts.defaults = defaults
        parts.landing = landing
        parts.frontApp = { front }
        parts.carryEvents = { events }
        let outline = FakeOutline()
        parts.carryOutline = { outline }
        parts.landingSettle = .milliseconds(1)
        let ownWindow = OwnWindowCover()
        parts.pointer = { Self.pointer }
        parts.ownWindowCovers = { _ in ownWindow.covers }
        let profiles = ProfilesModel()
        let preview = PreviewModel()
        let coordinator = TakeCoordinator(
            preview: preview, history: HistoryModel(profiles: profiles),
            vocabulary: VocabularyModel(), profiles: profiles, settings: settings, parts: parts)
        coordinator.store = store
        try await body(
            Rig(
                coordinator: coordinator, preview: preview, focus: focus, landing: landing,
                events: events, outline: outline, pastes: pastes, recognizer: recognizer,
                store: store,
                ownWindow: ownWindow))
    }

    /// Says one take and waits until it is stored, the `count`th.
    private func take(_ rig: Rig, count: Int = 1) async {
        let fed = rig.recognizer.fed
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed >= fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
        #expect(await eventually { (try? rig.store.takes(limit: 10).count) == count })
    }

    /// The key went down with Notes in front and came up in another app's field: the receipt
    /// is that app's, or undo refuses in the app that holds the text.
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

    /// The field is looked up at the one point read on the main thread, the point the own
    /// window check was asked about.
    @Test func thePointerIsReadOnceAndLookedUpThere() async throws {
        try await withRig { rig in
            rig.landing.pointed = Self.field
            await take(rig)
            #expect(rig.landing.pointedAt == [Self.pointer])
        }
    }

    /// Over awaaz's own window the hit test would be answered in this process, off the main
    /// thread, and trap (2026-10-28): it is never made, and the take carries on as if nothing
    /// were under the pointer.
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

    /// A click on awaaz's own window drops nothing and is never hit tested.
    @Test func aClickOnAwaazsOwnWindowDropsNothing() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.ownWindow.covers = true
            rig.events.click()
            try await Task.sleep(for: .milliseconds(30))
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

    /// With nothing focused, a copy the pasteboard refused ends the take on a failure, with
    /// what was copied before put back: no pill says Cmd-V for text that is not there, and
    /// nothing is carried to a click.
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

    @Test func aCarriedTakeDropsIntoTheNextClickedField() async throws {
        try await withRig { rig in
            await take(rig)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts == ["hello there"])
            #expect(rig.preview.phase == .carrying)
            #expect(rig.events.isListening)
            #expect(rig.outline.isShowing)
            // A click on nothing that takes text keeps carrying.
            rig.events.click()
            try await Task.sleep(for: .milliseconds(20))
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

    /// A click on a title bar or plain text brings back an earlier focus; nothing drops there.
    @Test func aClickOffEveryFieldDropsNothingIntoTheOldFocus() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            rig.landing.clickInField = false
            rig.events.click()
            try await Task.sleep(for: .milliseconds(30))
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
            try await Task.sleep(for: .milliseconds(30))
            #expect(rig.pastes.strokes == 1)
        }
    }

    /// Electron moves the focus a moment after the click: the drop waits for it rather than
    /// looking once and giving up.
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

    /// A second click while the first is still being checked is the one a person makes when
    /// the first seemed to do nothing; it is kept, not thrown away.
    @Test func aClickWhileTheLastIsCheckedIsKept() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            let box = CGPoint(x: 300, y: 500)
            rig.landing.fieldAt = box
            rig.landing.checkDelay = 0.03
            rig.events.click(at: CGPoint(x: 5, y: 5))
            #expect(await eventually { rig.landing.clickChecks >= 1 })
            rig.events.click(at: box)
            #expect(await eventually { rig.pastes.strokes == 1 })
        }
    }

    /// The words are on the clipboard while carried: a paste by hand ends the carry, so a later
    /// click cannot paste them a second time.
    @Test func aPasteByHandEndsTheCarry() async throws {
        try await withRig { rig in
            await take(rig)
            rig.events.paste()
            #expect(!rig.events.isListening)
            #expect(!rig.outline.isShowing)
            #expect(rig.preview.phase == .idle)
            rig.focus.now = FakeFocus.field
            rig.events.click()
            try await Task.sleep(for: .milliseconds(30))
            #expect(rig.pastes.strokes == 0)
        }
    }

    /// A click that finds no text box says so, and the take stays carried.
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

    /// The card's Done ends the carry as Escape does, the words kept on the clipboard.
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

    /// The real card window, off every screen with a pointer the test moves, while a take is
    /// carried: on the card it stands aside and lets clicks through, on Done it takes them, and
    /// a click on Done, sent to the window as AppKit would, ends the carry with the words kept.
    @Test func theCardStandsAsideAndItsDoneEndsTheCarry() async throws {
        try await withRig { rig in
            let panel = PreviewPanel(model: rig.preview)
            defer { panel.orderOut(nil) }
            let offScreen = CGRect(origin: CGPoint(x: -30_000, y: -30_000), size: panel.frame.size)
            panel.fixedFrame = offScreen
            var pointer = CGPoint(x: -60_000, y: -60_000)
            panel.pointer = { pointer }
            await take(rig)
            // The card in the window's content, centred at the bottom above the shadow margin,
            // reported from the top left. Done is inside it once the show has settled.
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
            // The content is the whole borderless window, reported from its top left.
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

    /// A click into a box, then one on a title bar while the first is still being checked:
    /// the second is the person's last word, so the first must not paste when its check comes
    /// back yes.
    @Test func aCheckOvertakenByANewerClickDoesNotPaste() async throws {
        try await withRig { rig in
            await take(rig)
            rig.focus.now = FakeFocus.field
            let box = CGPoint(x: 300, y: 500)
            rig.landing.fieldAt = box
            rig.landing.checkDelay = 0.05
            rig.events.click(at: box)
            #expect(await eventually { rig.landing.clickChecks >= 1 })
            rig.events.click(at: CGPoint(x: 5, y: 5))
            #expect(await eventually { rig.preview.phase == .carryMissed })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.events.isListening)
        }
    }

    /// A take said while a click is still being checked replaces the carry with both takes'
    /// words; the old check coming back yes must not paste the old words alone, nor end the new
    /// carry.
    @Test func aCheckFromAReplacedCarryDoesNotPaste() async throws {
        try await withRig { rig in
            await take(rig)
            rig.landing.checkDelay = 1
            rig.events.click()
            #expect(await eventually { rig.landing.clickChecks >= 1 })
            rig.landing.checkDelay = 0
            await take(rig, count: 2)
            #expect(rig.events.isListening)
            rig.focus.now = FakeFocus.field
            try await Task.sleep(for: .milliseconds(1200))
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
            try await Task.sleep(for: .milliseconds(50))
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
            try await Task.sleep(for: .milliseconds(50))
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

/// Boxes in a browser are remembered per site, so Slack in Arc is not ChatGPT in Arc.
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
        #expect(BoxesModel.isBrowser("company.thebrowser.Browser"))
        #expect(!BoxesModel.isBrowser("com.example.ternpad"))
    }

    @Test func aTerminalNeverLearnsEvenUnderAKey() {
        #expect(BoxesModel.neverLearns("com.apple.Terminal"))
        #expect(BoxesModel.neverLearns("com.microsoft.VSCode"))
        #expect(!BoxesModel.neverLearns("company.thebrowser.Browser#app.slack.com"))
    }
}

/// Remembered boxes live in the encrypted store, and an earlier build's plain preferences move
/// into it once and are cleared.
@MainActor
@Suite struct BoxStorageTests {
    @Test func boxesMoveOutOfPreferencesIntoTheStore() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-box-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var legacy = BoxMemory()
        legacy.record(
            LandingTakeTests.composer, app: "com.example.ternpad", name: "T3 Code", at: .now)
        defaults.set(try JSONEncoder().encode(legacy), forKey: BoxMemory.legacyDefaultsKey)

        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let model = BoxesModel(defaults: defaults)
        model.record(LandingTakeTests.composer, app: "com.tinyspeck.slackmacgap", name: "Slack")
        model.store = store
        #expect(defaults.data(forKey: BoxMemory.legacyDefaultsKey) == nil)
        #expect(model.memory.names["com.example.ternpad"] == "T3 Code")
        #expect(model.memory.names["com.tinyspeck.slackmacgap"] == "Slack")

        model.forget("com.example.ternpad")
        let reopened = BoxesModel(defaults: defaults)
        reopened.store = store
        #expect(reopened.memory.boxes["com.example.ternpad"] == nil)
        #expect(reopened.memory.boxes["com.tinyspeck.slackmacgap"]?.count == 1)
    }
}
