import AppKit
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Take text focus")
    struct FixableTextViewFocus {
        @Test func aKeyWindowFocusesTheTextAtOnce() {
            let (window, view) = Self.textView(in: KeyWindow())
            view.wantsFocus = true
            #expect(window.firstResponder === view)
        }

        @Test func anOpeningWindowFocusesTheTextWhenItBecomesKey() {
            let (window, view) = Self.textView(in: Self.window())
            view.wantsFocus = true
            #expect(window.firstResponder !== view)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(window.firstResponder === view)
        }

        @Test func anotherWindowBecomingKeyLeavesTheFocusAlone() {
            let (window, view) = Self.textView(in: Self.window())
            view.wantsFocus = true
            NotificationCenter.default.post(
                name: NSWindow.didBecomeKeyNotification, object: Self.window())
            #expect(window.firstResponder !== view)
        }

        @Test func theTextAsksOnceForFocus() {
            let (window, view) = Self.textView(in: Self.window())
            view.wantsFocus = true
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            window.makeFirstResponder(nil)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(window.firstResponder !== view)
        }

        private static func window() -> NSWindow {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
                backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            return window
        }

        private static func textView(in window: NSWindow) -> (NSWindow, FixableTextView) {
            let view = FixableTextView(usingTextLayoutManager: false)
            view.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
            window.contentView = view
            return (window, view)
        }
    }
}

private final class KeyWindow: NSWindow {
    convenience init() {
        self.init(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
            backing: .buffered, defer: true)
        isReleasedWhenClosed = false
    }

    override var isKeyWindow: Bool { true }
}
