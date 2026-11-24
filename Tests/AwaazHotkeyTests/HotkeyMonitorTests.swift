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

    @Test func aKeyIsRecordedWhenItWentDownNotWhenTheTapGotToIt() throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        let wentDown = ProcessInfo.processInfo.systemUptime - 2
        let stamp = EventStamp.nanoseconds.at(uptime: wentDown)
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false, stamped: stamp))
        #expect(abs(keys.lastDown - wentDown) < 0.001)
    }

    static let now: UInt64 = 1000 * 1_000_000_000
    static let offWindow: [UInt64] = [0, 989 * 1_000_000_000, now + 1, .max]

    @Test func aRecentNanosecondStampReadsOnTheUptimeClock() {
        #expect(HotkeyMonitor.uptime(of: 998 * 1_000_000_000, at: Self.now) == 998)
        #expect(HotkeyMonitor.uptime(of: Self.now, at: Self.now) == 1000)
    }

    @Test(arguments: offWindow)
    func aStampOutsideTheWindowGetsNoTime(_ stamp: UInt64) {
        #expect(HotkeyMonitor.uptime(of: stamp, at: Self.now) == nil)
    }

    @Test(arguments: [(1000.0, UInt64(23_995_000_000)), (10.5, UInt64(251_000_000))])
    func aStaleNanosecondStampThatFitsTheTickWindowGetsNoTime(uptime: Double, stamp: UInt64) {
        #expect(HotkeyMonitor.uptime(of: stamp, at: UInt64(uptime * 1e9)) == nil)
    }

    @Test func aHostTickStampJustAfterBootReadsEarlierThanTheKeyWentDown() {
        let reading = HotkeyMonitor.uptime(of: 4 * 24_000_000, at: 5 * 1_000_000_000)
        #expect(reading.map { $0 < 4 } ?? true)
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
