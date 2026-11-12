import AppKit
import Testing

@testable import AwaazInsert

/// The keys that end a carry: Escape, and Command with the key that pastes in the layout in
/// use, as a paste by hand.
@MainActor @Suite struct CarryKeysTests {
    @Test func escapeAndCommandVEndACarry() {
        #expect(GlobalCarryEvents.key(code: 53, flags: [], pasteCode: 9) == .escape)
        #expect(GlobalCarryEvents.key(code: 9, flags: .command, pasteCode: 9) == .paste)
        #expect(
            GlobalCarryEvents.key(code: 9, flags: [.command, .capsLock], pasteCode: 9) == .paste)
    }

    /// V alone types a letter, and Command Shift V pastes and matches style in some apps but
    /// not all; only a plain Command V is read as a paste.
    @Test func otherKeysDoNot() {
        #expect(GlobalCarryEvents.key(code: 9, flags: [], pasteCode: 9) == nil)
        #expect(GlobalCarryEvents.key(code: 9, flags: [.command, .shift], pasteCode: 9) == nil)
        #expect(GlobalCarryEvents.key(code: 8, flags: .command, pasteCode: 9) == nil)
    }

    /// On Dvorak, Paste is Command with the key that types V, 47, and Command with 9 is
    /// Command K; Dvorak - QWERTY Command keeps Paste on 9.
    @Test func thePasteKeyFollowsTheLayout() throws {
        let dvorak = try #require(KeyLayout.named("com.apple.keylayout.Dvorak"))
        let pasteCode = GlobalCarryEvents.pasteKeyCode(in: dvorak)
        #expect(pasteCode == 47)
        #expect(GlobalCarryEvents.key(code: 47, flags: .command, pasteCode: pasteCode) == .paste)
        #expect(GlobalCarryEvents.key(code: 9, flags: .command, pasteCode: pasteCode) == nil)
        let qwertyCommand = try #require(KeyLayout.named("com.apple.keylayout.DVORAK-QWERTYCMD"))
        #expect(GlobalCarryEvents.pasteKeyCode(in: qwertyCommand) == 9)
        #expect(GlobalCarryEvents.pasteKeyCode(in: nil) == 9)
    }
}
