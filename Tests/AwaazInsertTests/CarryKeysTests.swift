import AppKit
import Testing

@testable import AwaazInsert

/// The keys that end a carry: Escape, and Command V alone as a paste by hand.
@Suite struct CarryKeysTests {
    @Test func escapeAndCommandVEndACarry() {
        #expect(GlobalCarryEvents.key(code: 53, flags: []) == .escape)
        #expect(GlobalCarryEvents.key(code: 9, flags: .command) == .paste)
        #expect(GlobalCarryEvents.key(code: 9, flags: [.command, .capsLock]) == .paste)
    }

    /// V alone types a letter, and Command Shift V or Command Option Shift V paste and match
    /// style in some apps but not all; only a plain Command V is read as a paste.
    @Test func otherKeysDoNot() {
        #expect(GlobalCarryEvents.key(code: 9, flags: []) == nil)
        #expect(GlobalCarryEvents.key(code: 9, flags: [.command, .shift]) == nil)
        #expect(GlobalCarryEvents.key(code: 8, flags: .command) == nil)
    }
}
