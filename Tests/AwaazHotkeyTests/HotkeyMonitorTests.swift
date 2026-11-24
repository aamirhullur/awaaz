import AwaazCore
import CoreGraphics
import Foundation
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

    @Test func theKeyTapSeesKeyDownsOnly() {
        #expect(HotkeyMonitor.keyMask == Self.bit(.keyDown))
    }

    @Test func aNewMonitorHasNoTapUntilAskedForEvents() {
        #expect(!HotkeyMonitor(hotkey: .fnGlobe, keys: PersonKeys()).isActive)
    }

    static func ticks(atUptime uptime: Double) -> UInt64 {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return UInt64(uptime * 1e9 * Double(timebase.denom) / Double(timebase.numer))
    }

    func keyDown(
        tagged: Bool, repeating: Bool = false,
        at uptime: Double = ProcessInfo.processInfo.systemUptime
    ) throws -> CGEvent {
        let source = try #require(CGEventSource(stateID: .hidSystemState))
        if tagged {
            source.userData = PersonKeys.awaazTag
        }
        let event = try #require(
            CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
        event.timestamp = Self.ticks(atUptime: uptime)
        return event
    }

    @Test func aKeyIsRecordedWhenItWentDownNotWhenTheTapGotToIt() throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        let wentDown = ProcessInfo.processInfo.systemUptime - 2
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false, at: wentDown))
        #expect(abs(keys.lastDown - wentDown) < 0.001)
    }

    @Test func aKeyStampedLaterThanTheTapSawItIsRecordedNoLater() throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        let stamped = ProcessInfo.processInfo.systemUptime + 100
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false, at: stamped))
        #expect(keys.lastDown <= ProcessInfo.processInfo.systemUptime)
    }

    @Test func onlyThePersonsKeyDownsAndRepeatsMoveTheirLastKey() throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        monitor.handle(type: .keyDown, event: try keyDown(tagged: true))
        #expect(keys.downs == 0)
        #expect(keys.lastDown == -.infinity)
        let pressed = ProcessInfo.processInfo.systemUptime
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false))
        #expect(keys.downs == 1)
        #expect(keys.lastDown >= pressed)
        let repeated = ProcessInfo.processInfo.systemUptime
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false, repeating: true))
        #expect(keys.downs == 2)
        #expect(keys.lastDown >= repeated)
        let shift = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: true))
        shift.type = .flagsChanged
        monitor.handle(type: .flagsChanged, event: shift)
        #expect(keys.downs == 2)
    }
}
