import AwaazInsert
import Foundation

extension TakeCoordinator.Parts {
    /// The parts of an E2E run in `root`, where every take hears `heard`: keys the harness
    /// posts, a tone for a microphone, fixed words for a recognizer, and `E2EOutside` for the
    /// rest of the Mac, with pastes landing in `E2EMode.landingLog`. The take in between, its
    /// decoder, coordinator, shaping, store and pill, is the real one.
    mutating func e2e(root: URL, heard: String) {
        let outside = E2EOutside()
        let log = LandingLog(file: E2EMode.landingLog(in: root))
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
    }
}
