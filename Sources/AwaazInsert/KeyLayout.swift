import Carbon.HIToolbox
import CoreGraphics
import Foundation

// ADR 0005 D118
struct KeyLayout: Sendable {
    let data: Data
    let keyboardType: UInt32

    init(data: Data, keyboardType: UInt32 = UInt32(LMGetKbdType())) {
        self.data = data
        self.keyboardType = keyboardType
    }

    // ADR 0005 D119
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

    // ADR 0005 D120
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
    // ADR 0005 D121
    @MainActor static func current() -> KeyLayout? {
        layout(of: TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
            ?? layout(
                of: TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue())
    }

    // ADR 0005 D122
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
