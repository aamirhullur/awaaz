import AppKit
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Take text focus")
    struct FixableTextViewFocus {
        @Test func aKeyWindowFocusesTheTextAtOnce() {
            let (window, view) = Self.textView(in: Windows.key())
            defer { window.close() }
            view.wantsFocus = true
            #expect(window.firstResponder === view)
        }

        @Test func anOpeningWindowFocusesTheTextWhenItBecomesKey() {
            let (window, view) = Self.textView(in: Windows.plain())
            defer { window.close() }
            view.wantsFocus = true
            #expect(window.firstResponder !== view)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(window.firstResponder === view)
        }

        @Test func anotherWindowBecomingKeyLeavesTheFocusAlone() {
            let (window, view) = Self.textView(in: Windows.plain())
            let other = Windows.plain()
            defer {
                window.close()
                other.close()
            }
            view.wantsFocus = true
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: other)
            #expect(window.firstResponder !== view)
        }

        @Test func theTextAsksOnceForFocus() {
            let (window, view) = Self.textView(in: Windows.plain())
            defer { window.close() }
            view.wantsFocus = true
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            window.makeFirstResponder(nil)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(window.firstResponder !== view)
        }

        private static func textView(in window: NSWindow) -> (NSWindow, FixableTextView) {
            let view = FixableTextView(usingTextLayoutManager: false)
            view.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
            window.contentView = view
            return (window, view)
        }
    }
}
