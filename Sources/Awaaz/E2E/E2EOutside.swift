import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazInsert
import Foundation

// ADR 0013 D42
nonisolated struct E2EOutside: FocusReading, AccessibilityReading, PasteboardReading,
    FieldEditing, OtherAudioMuting, FieldWatching
{
    static let app = FrontmostApp(
        bundleID: "\(E2EMode.bundleID).field", name: "E2E Field",
        pid: ProcessInfo.processInfo.processIdentifier)

    static let field = FocusSnapshot(
        pid: app.pid, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)

    func snapshot(locatingCaret: Bool) -> FocusSnapshot? { Self.field }

    func frontmostApp() -> FrontmostApp? { Self.app }

    func windowTitle(pid: pid_t) -> String? { "Landing" }

    func focusedText() -> FocusedText { FocusedText() }

    func windowText(pid: pid_t) -> String { "" }

    var changeCount: Int { 0 }

    func string() -> String? { nil }

    func frontmostBundleID() -> String? { Self.app.bundleID }

    // ADR 0013 D43
    func focusedField() -> EditableField? { nil }

    func select(_ range: Range<Int>, in field: FieldElement) -> Bool { false }

    func selections(of field: FieldElement) -> AsyncStream<Range<Int>?> {
        AsyncStream { $0.finish() }
    }

    func replaceSelection(with text: String, in field: FieldElement) -> Bool { false }

    func muteIfAudible(sparing exceptions: Set<String>, calls: Set<String>) -> OutputRoute? { nil }

    func unmute() {}

    func prepare() {}

    func watch(_ receipt: Receipt, take: UUID) {}

    func takeWillStart() {}

    func stop() {}

    func awaazWillWrite(pid: pid_t?) {}
}
