import CoreGraphics
import Foundation

/// Posts key strokes as HID system state CGEvents, a key down followed by a key up. A letter
/// shortcut goes on the key that types its letter in the current layout, read at each post.
public struct SystemKeyEvents: KeyEventPosting {
    public init() {}

    public func post(_ stroke: KeyStroke) throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw PasteFailure.keyEventUnavailable(stroke)
        }
        let keyCode = Self.keyCode(for: stroke, in: Self.currentLayout(for: stroke))
        guard
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            throw PasteFailure.keyEventUnavailable(stroke)
        }
        down.flags = stroke.flags
        up.flags = stroke.flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// The key to post: the one typing the stroke's letter in `layout`, else its own key code.
    static func keyCode(for stroke: KeyStroke, in layout: KeyLayout?) -> CGKeyCode {
        guard let character = stroke.character, let layout else { return stroke.keyCode }
        return layout.keyCode(typing: character, preferring: stroke.keyCode) ?? stroke.keyCode
    }

    /// The current layout when the stroke has a letter to find. The input source state is read
    /// on the main thread only, where pastes run; elsewhere the stroke keeps its key code.
    private static func currentLayout(for stroke: KeyStroke) -> KeyLayout? {
        guard stroke.character != nil, Thread.isMainThread else { return nil }
        return MainActor.assumeIsolated { KeyLayout.current() }
    }
}
