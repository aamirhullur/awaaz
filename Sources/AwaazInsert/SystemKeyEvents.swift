import AwaazCore
import CoreGraphics
import Foundation

// ADR 0005 D248
/// Posts key strokes as HID system state CGEvents, a key down followed by a key up.
public struct SystemKeyEvents: KeyEventPosting {
    public init() {}

    @MainActor public func post(_ stroke: KeyStroke) throws {
        let layout = stroke.character == nil ? nil : KeyLayout.current()
        for event in try Self.events(for: stroke, in: layout) {
            event.post(tap: .cghidEventTap)
        }
    }

    static func events(for stroke: KeyStroke, in layout: KeyLayout?) throws -> [CGEvent] {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw PasteFailure.keyEventUnavailable(stroke)
        }
        // ADR 0004 D87
        source.userData = PersonKeys.awaazTag
        let keyCode = keyCode(for: stroke, in: layout)
        return try [true, false].map { isDown in
            guard
                let event = CGEvent(
                    keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown)
            else { throw PasteFailure.keyEventUnavailable(stroke) }
            event.flags = stroke.flags
            return event
        }
    }

    static func keyCode(for stroke: KeyStroke, in layout: KeyLayout?) -> CGKeyCode {
        guard let character = stroke.character, let layout else { return stroke.keyCode }
        return layout.keyCode(typing: character, preferring: stroke.keyCode) ?? stroke.keyCode
    }
}
