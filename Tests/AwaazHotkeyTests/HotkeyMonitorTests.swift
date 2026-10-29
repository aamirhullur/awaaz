import AwaazCore
import CoreGraphics
import Testing

@testable import AwaazHotkey

@Suite struct HotkeyMonitorTests {
    static func bit(_ type: CGEventType) -> CGEventMask {
        CGEventMask(1) << CGEventMask(type.rawValue)
    }

    @Test func theLongLivedTapSeesModifierChangesAndNoKeystrokes() {
        #expect(HotkeyMonitor.hotkeyMask == Self.bit(.flagsChanged))
        #expect(HotkeyMonitor.hotkeyMask & Self.bit(.keyDown) == 0)
        #expect(HotkeyMonitor.hotkeyMask & Self.bit(.keyUp) == 0)
    }

    @Test func theEscapeTapSeesKeyDownsOnly() {
        #expect(HotkeyMonitor.escapeMask == Self.bit(.keyDown))
    }

    @Test func aNewMonitorHasNoTapUntilAskedForEvents() {
        #expect(!HotkeyMonitor(hotkey: .fnGlobe).isActive)
    }
}
