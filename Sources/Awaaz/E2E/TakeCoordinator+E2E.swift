import AwaazContext
import AwaazCore
import AwaazInsert
import Foundation
import Synchronization

extension TakeCoordinator.Parts {
    // ADR 0013 D58
    mutating func e2e(
        root: URL, heard: String, carries: Bool = E2EMode.carries,
        readsFocus: Bool = E2EMode.readsFocus
    ) {
        let outside = E2EOutside()
        let log = LandingLog(file: E2EMode.landingLog(in: root))
        // ADR 0013 D59
        let clipboard: any PasteboardWriting =
            carries ? PrivateClipboard() : GeneralPasteboardWriter()
        hotkey = { hotkey, _ in PostedHotkey(hotkey: hotkey, listens: true) }
        capture = ToneCapture()
        if !BenchControl.real { recognizer = FixedRecognizer(words: heard) }
        if BenchControl.paced || BenchControl.real { capture = PacedAudio() }
        if BenchControl.paced { recognizer = PacedRecognizer() }
        focus = outside
        accessibility = outside
        pasteboard = outside
        paster = { Paster(events: log, pasteboard: log, writes: $0, copyPasteboard: clipboard) }
        undoer = { Undoer(field: outside, events: log, writes: $0) }
        fieldEditor = outside
        watcher = { _, _ in outside }
        otherAudio = outside
        rawShortcutHeld = { false }
        frontApp = { nil }
        // ADR 0013 D416
        if readsFocus {
            focus = AccessibilityFocusReader()
            accessibility = SystemAccessibility()
            notePressRead = { E2EMode.notePressRead($0, in: root) }
        }
        if carries {
            focus = AccessibilityFocusReader()
            landing = ClickOnlyLanding()
        }
    }
}

// ADR 0013 D60
nonisolated struct ClickOnlyLanding: LandingFinding {
    private let real = AccessibilityLandingFinder()

    func field(at point: CGPoint, in pid: pid_t) -> LandingField? { nil }
    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? { nil }
    func focusedPrint() -> BoxPrint? { nil }
    func site(in pid: pid_t) -> String? { nil }
    func focus(_ field: LandingField) -> Bool { false }
    func focusChanges(in pid: pid_t) -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    // ADR 0013 D61
    func clickFocusedField(at point: CGPoint) -> Bool { real.clickFocusedField(at: point) }
}

// ADR 0013 D62
nonisolated final class PrivateClipboard: PasteboardWriting {
    private let state = Mutex((contents: PasteboardContents(items: []), changeCount: 0))

    var changeCount: Int { state.withLock { $0.changeCount } }

    func contents() -> PasteboardContents { state.withLock { $0.contents } }

    func write(_ contents: PasteboardContents) throws -> Int {
        state.withLock { state in
            state.contents = contents
            state.changeCount += 1
            return state.changeCount
        }
    }
}
