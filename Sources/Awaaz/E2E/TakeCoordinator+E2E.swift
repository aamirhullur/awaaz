import AwaazCore
import AwaazInsert
import Foundation
import Synchronization

extension TakeCoordinator.Parts {
    /// The parts of an E2E run in `root`, where every take hears `heard`: keys the harness
    /// posts, a tone for a microphone, fixed words for a recognizer, and `E2EOutside` for the
    /// rest of the Mac, with pastes landing in `E2EMode.landingLog`. The take in between, its
    /// decoder, coordinator, shaping, store and pill, is the real one.
    mutating func e2e(root: URL, heard: String, carries: Bool = E2EMode.carries) {
        let outside = E2EOutside()
        // A carry run copies its takes to a clipboard of its own: a carried take goes on the
        // clipboard, and the person's own was overwritten by one (2026-11-12).
        let log =
            carries
            ? LandingLog(file: E2EMode.landingLog(in: root), clipboard: PrivateClipboard())
            : LandingLog(file: E2EMode.landingLog(in: root))
        hotkey = { PostedHotkey(hotkey: $0, listens: true) }
        capture = ToneCapture()
        recognizer = FixedRecognizer(words: heard)
        focus = outside
        accessibility = outside
        pasteboard = outside
        paster = { Paster(events: log, pasteboard: log, writes: $0) }
        undoer = { Undoer(field: outside, events: log, writes: $0) }
        fieldEditor = outside
        watcher = { _ in outside }
        otherAudio = outside
        rawShortcutHeld = { false }
        frontApp = { nil }
        if carries {
            focus = AccessibilityFocusReader()
            landing = ClickOnlyLanding()
        }
    }
}

/// Landing for an `--e2e-carry` run: a click's field is checked in the real app, read only,
/// and nothing else is found or focused, so a take lands only by a click and never moves the
/// person's focus.
nonisolated struct ClickOnlyLanding: LandingFinding {
    private let real = AccessibilityLandingFinder()

    func field(at point: CGPoint, in pid: pid_t) -> LandingField? { nil }
    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? { nil }
    func focusedPrint() -> BoxPrint? { nil }
    func site(in pid: pid_t) -> String? { nil }
    func focus(_ field: LandingField) -> Bool { false }
    /// Called only by a drop, which asks `ownWindowCovers(` first, so the hit test never runs
    /// over awaaz's own window.
    func clickFocusedField(at point: CGPoint) -> Bool { real.clickFocusedField(at: point) }
}

/// A clipboard held in memory, for an `--e2e-carry` run, so its takes never reach the
/// person's.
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
