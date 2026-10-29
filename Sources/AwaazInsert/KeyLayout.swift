import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// A keyboard layout's Unicode key data, asked which virtual key types a character. Apps read a
/// synthesized Cmd+key through the current layout, so on Dvorak Cmd+V is key code 47, not the
/// ANSI V position, 9. The key is looked up with Command held: layouts such as Dvorak - QWERTY
/// Command and the non-Latin ones (Russian, Greek, Hebrew) type a different letter with Command,
/// and that letter is the one the shortcut matches.
struct KeyLayout: Sendable {
    let data: Data
    let keyboardType: UInt32

    init(data: Data, keyboardType: UInt32 = UInt32(LMGetKbdType())) {
        self.data = data
        self.keyboardType = keyboardType
    }

    /// The key code that types `character` with Command held, else with no modifiers; nil when
    /// no key of the 128 does. `preferred` wins when it types it too, the lowest code otherwise.
    func keyCode(
        typing character: Character, preferring preferred: CGKeyCode? = nil
    )
        -> CGKeyCode?
    {
        let target = String(character)
        for modifiers in [UInt32(cmdKey), 0] {
            if let preferred, self.character(at: preferred, modifiers: modifiers) == target {
                return preferred
            }
            if let code = (0..<128).first(where: {
                self.character(at: CGKeyCode($0), modifiers: modifiers) == target
            }) {
                return CGKeyCode(code)
            }
        }
        return nil
    }

    /// What the key types with the given Carbon modifiers (cmdKey and the like), dead keys off.
    func character(at keyCode: CGKeyCode, modifiers: UInt32) -> String? {
        data.withUnsafeBytes { raw -> String? in
            guard let base = raw.baseAddress else { return nil }
            var deadKeys: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(
                base.assumingMemoryBound(to: UCKeyboardLayout.self), keyCode,
                UInt16(kUCKeyActionDown), (modifiers >> 8) & 0xFF, keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length,
                &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}

extension KeyLayout {
    /// The layout keys are typed through now. An input method (Japanese, Chinese) has no key
    /// data of its own, so it falls back to the ASCII capable layout it types Latin with.
    /// Reads the input source state, so main thread only; about 0.03 ms with a full scan.
    @MainActor static func current() -> KeyLayout? {
        layout(of: TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
            ?? layout(
                of: TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue())
    }

    /// An installed layout by input source id, such as com.apple.keylayout.Dvorak, without
    /// selecting it.
    @MainActor static func named(_ id: String) -> KeyLayout? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue()
        return layout(of: (sources as? [TISInputSource])?.first)
    }

    private static func layout(of source: TISInputSource?) -> KeyLayout? {
        guard let source,
            let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.isEmpty ? nil : KeyLayout(data: data)
    }
}
