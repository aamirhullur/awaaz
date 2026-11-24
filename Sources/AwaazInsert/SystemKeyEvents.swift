import CoreGraphics
import Foundation

// ADR 0005 D248
/// Posts key strokes as HID system state CGEvents, a key down followed by a key up.
public struct SystemKeyEvents: KeyEventPosting {
    public init() {}

    @MainActor public func post(_ stroke: KeyStroke) throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw PasteFailure.keyEventUnavailable(stroke)
        }
        let keyCode = Self.keyCode(
            for: stroke, in: stroke.character == nil ? nil : KeyLayout.current())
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

    static func keyCode(for stroke: KeyStroke, in layout: KeyLayout?) -> CGKeyCode {
        guard let character = stroke.character, let layout else { return stroke.keyCode }
        return layout.keyCode(typing: character, preferring: stroke.keyCode) ?? stroke.keyCode
    }
}
