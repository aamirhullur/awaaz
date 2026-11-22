import AppKit
import Testing

@testable import AwaazInsert

// ADR 0005 D165
@MainActor @Suite struct CarryKeysTests {
    @Test func escapeAndCommandVEndACarry() {
        #expect(GlobalCarryEvents.key(code: 53, flags: [], pasteCode: 9) == .escape)
        #expect(GlobalCarryEvents.key(code: 9, flags: .command, pasteCode: 9) == .paste)
        #expect(
            GlobalCarryEvents.key(code: 9, flags: [.command, .capsLock], pasteCode: 9) == .paste)
    }

    // ADR 0005 D166
    @Test func otherKeysDoNot() {
        #expect(GlobalCarryEvents.key(code: 9, flags: [], pasteCode: 9) == nil)
        #expect(GlobalCarryEvents.key(code: 9, flags: [.command, .shift], pasteCode: 9) == nil)
        #expect(GlobalCarryEvents.key(code: 8, flags: .command, pasteCode: 9) == nil)
    }

    // ADR 0005 D167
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
