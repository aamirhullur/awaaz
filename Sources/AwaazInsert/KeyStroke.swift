import CoreGraphics

// ADR 0005 D233
/// A key press to synthesize: a virtual key code and the modifiers held with it.
public struct KeyStroke: Sendable, Equatable {
    public var keyCode: CGKeyCode
    public var flags: CGEventFlags
    public var character: Character?

    public init(keyCode: CGKeyCode, flags: CGEventFlags, character: Character? = nil) {
        self.keyCode = keyCode
        self.flags = flags
        self.character = character
    }

    /// Cmd+V, the paste stroke: 9 is V on US, 47 on Dvorak.
    public static let commandV = KeyStroke(keyCode: 9, flags: .maskCommand, character: "v")

    /// Delete (backspace) with no modifiers, which removes the selection.
    public static let delete = KeyStroke(keyCode: 51, flags: [])
}
