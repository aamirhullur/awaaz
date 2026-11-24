import AwaazCore
import AwaazTestSupport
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

    func keyDown(
        tagged: Bool, repeating: Bool = false,
        stamped timestamp: UInt64 = EventStamp.nanoseconds.at(
            uptime: ProcessInfo.processInfo.systemUptime)
    ) throws -> CGEvent {
        let source = try #require(CGEventSource(stateID: .hidSystemState))
        if tagged {
            source.userData = PersonKeys.awaazTag
        }
        let event = try #require(
            CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
        event.timestamp = timestamp
        return event
    }

    @Test(arguments: EventStamp.allCases)
    func aKeyIsRecordedWhenItWentDownNotWhenTheTapGotToIt(_ stamp: EventStamp) throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        let wentDown = ProcessInfo.processInfo.systemUptime - 2
        monitor.handle(
            type: .keyDown, event: try keyDown(tagged: false, stamped: stamp.at(uptime: wentDown)))
        #expect(abs(keys.lastDown - wentDown) < 0.001)
    }

    @Test(arguments: [
        0, EventStamp.nanoseconds.at(uptime: ProcessInfo.processInfo.systemUptime + 3600),
    ])
    func aKeyStampedOnNeitherClockCountsWithNoTime(_ timestamp: UInt64) throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false, stamped: timestamp))
        #expect(keys.downs == 1)
        #expect(keys.lastDown == -.infinity)
    }

    @Test func aKeyStampedInHostTicksGetsNoTime() throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        let stamp = EventStamp.hostTicks.at(uptime: ProcessInfo.processInfo.systemUptime)
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false, stamped: stamp))
        #expect(keys.downs == 1)
        #expect(keys.lastDown == -.infinity)
    }

    @Test func onlyThePersonsKeyDownsAndRepeatsMoveTheirLastKey() throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        monitor.handle(type: .keyDown, event: try keyDown(tagged: true))
        #expect(keys.downs == 0)
        #expect(keys.lastDown == -.infinity)
        let pressed = ProcessInfo.processInfo.systemUptime - 1
        let press = try keyDown(tagged: false, stamped: EventStamp.nanoseconds.at(uptime: pressed))
        monitor.handle(type: .keyDown, event: press)
        #expect(keys.downs == 1)
        #expect(abs(keys.lastDown - pressed) < 0.001)
        let repeated = pressed + 0.5
        let repetition = try keyDown(
            tagged: false, repeating: true, stamped: EventStamp.nanoseconds.at(uptime: repeated))
        monitor.handle(type: .keyDown, event: repetition)
        #expect(keys.downs == 2)
        #expect(abs(keys.lastDown - repeated) < 0.001)
        let shift = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: true))
        shift.type = .flagsChanged
        monitor.handle(type: .flagsChanged, event: shift)
        #expect(keys.downs == 2)
    }
}
