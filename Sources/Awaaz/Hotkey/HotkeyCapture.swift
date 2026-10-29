import AwaazCore
import AwaazHotkey

/// What recording a new push-to-talk key has seen: modifier keys held and let go with nothing
/// else make a modifier hotkey of every key that was down at once; an ordinary key pressed
/// with modifiers makes a key combo. Pure: the recorder hands it the window's key events.
struct HotkeyCapture: Equatable {
    /// What one event did to the recording.
    enum Outcome: Equatable {
        /// Still recording.
        case recording
        /// The keys are chosen.
        case recorded(Hotkey)
        /// Escape on its own: the recording ends with the key as it was.
        case cancelled
        /// Not a key that can start takes; recording goes on with this said under it.
        case rejected(String)
    }

    /// The modifier keys down right now, which the recorder draws as they are pressed.
    private(set) var held: Set<Hotkey.ModifierKey> = []
    /// Every modifier key down at once since the last time none was.
    private var peak: Set<Hotkey.ModifierKey> = []

    static let escapeKeyCode = 53

    /// F1 to F20 in order, which can start takes with no modifier: nothing types them.
    static let functionKeyCodes: [Int] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// The modifier flags changed, `flags` with the device bits that tell the sides apart.
    mutating func flagsChanged(_ flags: UInt64) -> Outcome {
        held = Hotkey.ModifierKey.down(in: flags)
        guard held.isEmpty else {
            peak.formUnion(held)
            return .recording
        }
        defer { peak = [] }
        return peak.isEmpty ? .recording : .recorded(.modifierKeys(peak))
    }

    /// An ordinary key went down, printed as `key`, with `modifiers` held.
    mutating func keyDown(keyCode: Int, key: String, modifiers: Set<Hotkey.Modifier>) -> Outcome {
        // The modifiers held were for this key, not a hotkey of their own.
        peak = []
        if keyCode == Self.escapeKeyCode, modifiers.isEmpty { return .cancelled }
        if modifiers.isEmpty, !Self.functionKeyCodes.contains(keyCode) {
            return .rejected(
                "Hold Command, Option, Control or Shift with \(key), or use modifier keys alone.")
        }
        return .recorded(.keyCombo(keyCode: keyCode, key: key, modifiers: modifiers))
    }

    /// The name printed on the key with `keyCode`, for keys whose character says nothing, or
    /// nil for the ones that type what is printed on them.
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
