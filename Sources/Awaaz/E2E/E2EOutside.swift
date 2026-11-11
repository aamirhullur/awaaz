import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazInsert
import Foundation

/// Everything outside the app as an E2E run's takes see it, so a take reads and changes nothing
/// of the person's: one empty text field, focused in a pretend app in front, which a take
/// pastes into through `LandingLog`; a clipboard that never changes; no other audio to mute;
/// no fixes to watch and no field to undo in. The field belongs to the E2E app's own process,
/// which nothing here reads through Accessibility.
nonisolated struct E2EOutside: FocusReading, AccessibilityReading, PasteboardReading,
    FieldEditing, OtherAudioMuting, FieldWatching
{
    /// The pretend app a take lands in, and is stored as going to.
    static let app = FrontmostApp(
        bundleID: "\(E2EMode.bundleID).field", name: "E2E Field",
        pid: ProcessInfo.processInfo.processIdentifier)

    /// The focused field: editable, not secure, its caret at the start.
    static let field = FocusSnapshot(
        pid: app.pid, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)

    func snapshot() -> FocusSnapshot? { Self.field }

    func frontmostApp() -> FrontmostApp? { Self.app }

    func windowTitle(pid: pid_t) -> String? { "Landing" }

    func focusedText() -> FocusedText { FocusedText() }

    func windowText(pid: pid_t) -> String { "" }

    var changeCount: Int { 0 }

    func string() -> String? { nil }

    func frontmostBundleID() -> String? { Self.app.bundleID }

    /// No field can be edited, so Undo Last Take refuses before it would select or delete.
    func focusedField() -> EditableField? { nil }

    func select(_ range: Range<Int>) -> Bool { false }

    func replaceSelection(with text: String) -> Bool { false }

    func muteIfAudible(sparing exceptions: Set<String>) -> Bool { false }

    func unmute() {}

    func prepare() {}

    func watch(_ receipt: Receipt, take: UUID) {}

    func takeWillStart() {}

    func stop() {}

    func awaazWillWrite(pid: pid_t?) {}
}
