import AwaazCore
import AwaazHotkey

// ADR 0004 D5
struct HotkeyCapture: Equatable {
    enum Outcome: Equatable {
        case recording
        case recorded(Hotkey)
        case cancelled
        case rejected(String)
    }

    private(set) var held: Set<Hotkey.ModifierKey> = []
    private var peak: Set<Hotkey.ModifierKey> = []

    static let escapeKeyCode = 53

    // ADR 0004 D6
    static let functionKeyCodes: [Int] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    // ADR 0004 D7
    mutating func flagsChanged(_ flags: UInt64) -> Outcome {
        held = Hotkey.ModifierKey.down(in: flags)
        guard held.isEmpty else {
            peak.formUnion(held)
            return .recording
        }
        defer { peak = [] }
        return peak.isEmpty ? .recording : .recorded(.modifierKeys(peak))
    }

    mutating func keyDown(keyCode: Int, key: String, modifiers: Set<Hotkey.Modifier>) -> Outcome {
        // ADR 0004 D8
        peak = []
        if keyCode == Self.escapeKeyCode, modifiers.isEmpty { return .cancelled }
        if modifiers.isEmpty, !Self.functionKeyCodes.contains(keyCode) {
            return .rejected(
                "Hold Command, Option, Control or Shift with \(key), or use modifier keys alone.")
        }
        return .recorded(.keyCombo(keyCode: keyCode, key: key, modifiers: modifiers))
    }

    static func specialName(keyCode: Int) -> String? {
        if let index = functionKeyCodes.firstIndex(of: keyCode) {
            return "F\(index + 1)"
        }
        return switch keyCode {
        case 49: "Space"
        case 36: "Return"
        case 76: "Enter"
        case 48: "Tab"
        case 51: "Delete"
        case 117: "Forward Delete"
        case 123: "Left Arrow"
        case 124: "Right Arrow"
        case 125: "Down Arrow"
        case 126: "Up Arrow"
        case 115: "Home"
        case 119: "End"
        case 116: "Page Up"
        case 121: "Page Down"
        case 53: "Escape"
        default: nil
        }
    }
}
