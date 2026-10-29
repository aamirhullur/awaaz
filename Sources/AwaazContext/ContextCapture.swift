import AwaazCore
import Foundation
import os

/// Assembles the take context once, at hotkey down. Nothing here runs between takes.
public struct ContextCapture: Sendable {
    /// Field text longer than this is dropped rather than carried into the prompt.
    public static let fieldTextLimit = 20000

    private let focus: @Sendable () -> FocusSnapshot?
    private let reader: any AccessibilityReading
    private let clipboard: ClipboardWatcher

    /// Production capture over the system; `focus` is the focus reader's `snapshot`.
    public init(focus: @escaping @Sendable () -> FocusSnapshot?) {
        self.init(focus: focus, reader: SystemAccessibility(), clipboard: ClipboardWatcher())
    }

    /// Capture over the given seams; tests pass fakes.
    public init(
        focus: @escaping @Sendable () -> FocusSnapshot?, reader: some AccessibilityReading,
        clipboard: ClipboardWatcher
    ) {
        self.focus = focus
        self.reader = reader
        self.clipboard = clipboard
    }

    /// The frontmost app, its focused window title, the focus, selection, field text and the
    /// clipboard text if its change count moved past `clipboardSince`. A secure focus yields no
    /// selection, field text or clipboard: none of them is even read.
    public func snapshot(clipboardSince: Int?) -> TakeContext {
        let focus = focus()
        let app = reader.frontmostApp()
        var context = TakeContext(
            appBundleID: app?.bundleID,
            appName: app?.name,
            windowTitle: app.flatMap { reader.windowTitle(pid: $0.pid) },
            focus: focus,
            startedAt: .now)
        // A password field's selection and value are the secret, and the clipboard beside one
        // is likely the password just pasted into it.
        guard focus?.isSecure != true else {
            Log.context.debug("secure field focused, text and clipboard not read")
            return context
        }
        let text = reader.focusedText()
        context.fieldText = text.value.flatMap { $0.count < Self.fieldTextLimit ? $0 : nil }
        if text.value != nil, context.fieldText == nil {
            Log.context.debug("field text dropped, over the limit")
        }
        context.selection = text.selection.flatMap { $0.isEmpty ? nil : $0 }
        context.clipboard = clipboardSince.flatMap { clipboard.changed(since: $0) }
        return context
    }
}
