import AppKit
import AwaazCore
import CoreGraphics
import KeyboardShortcuts

extension Hotkey.ModifierKey {
    /// The virtual key code the key reports in flagsChanged events.
    public var keyCode: Int64 {
        switch self {
        case .fn: 63
        case .leftControl: 59
        case .rightControl: 62
        case .leftOption: 58
        case .rightOption: 61
        case .leftShift: 56
        case .rightShift: 60
        case .leftCommand: 55
        case .rightCommand: 54
        }
    }

    /// The flag bit that is set while this one key is down: the device bits tell the sides
    /// apart, and Fn has the one flag of its own.
    public var flag: UInt64 {
        switch self {
        case .fn: CGEventFlags.maskSecondaryFn.rawValue
        case .leftControl: 0x0001
        case .leftShift: 0x0002
        case .rightShift: 0x0004
        case .leftCommand: 0x0008
        case .rightCommand: 0x0010
        case .leftOption: 0x0020
        case .rightOption: 0x0040
        case .rightControl: 0x2000
        }
    }

    /// The key a flagsChanged event's key code belongs to.
    public init?(keyCode: Int64) {
        guard let key = Self.allCases.first(where: { $0.keyCode == keyCode }) else { return nil }
        self = key
    }

    /// The modifier keys down in `flags`, sides told apart.
    public static func down(in flags: UInt64) -> Set<Self> {
        Set(allCases.filter { flags & $0.flag != 0 })
    }
}

extension Hotkey.Modifier {
    /// The AppKit flag, for the key combo's Carbon registration.
    var eventFlag: NSEvent.ModifierFlags {
        switch self {
        case .fn: .function
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        }
    }

    /// The modifiers held in AppKit `flags`, either side, Fn left out: arrows and function keys
    /// report Fn on their own, and a key combo never needs it.
    public static func held(in flags: NSEvent.ModifierFlags) -> Set<Self> {
        Set([Self.control, .option, .shift, .command].filter { flags.contains($0.eventFlag) })
    }
}

extension Hotkey {
    /// The system hotkey a key combo registers, which delivers its press and release without
    /// the app seeing any other keystroke, and keeps the combo from reaching the app in front.
    public var shortcut: KeyboardShortcuts.Shortcut? {
        guard case .keyCombo(let keyCode, _, let modifiers) = self else { return nil }
        return KeyboardShortcuts.Shortcut(
            KeyboardShortcuts.Key(rawValue: keyCode),
            modifiers: NSEvent.ModifierFlags(modifiers.map(\.eventFlag)))
    }
}
