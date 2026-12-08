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
        let event = try keyDown(tagged: false, stamped: stamp.at(uptime: wentDown))
        monitor.handle(type: .keyDown, event: event)
        #expect(keys.downs == 1)
        #expect(abs(keys.lastDown - wentDown) < 0.001)
    }

    static let appleSilicon = HotkeyMonitor.Timebase(numer: 125, denom: 3)
    static let now: UInt64 = 1000 * 1_000_000_000
    static let offWindow: [UInt64] = [
        0, 989 * 1_000_000_000, now + 1, .max, 23_736_000_000, 24_000_000_001,
    ]

    static func time(
        _ seconds: Double, _ unit: HotkeyMonitor.KeyTime.Unit
    ) -> HotkeyMonitor.KeyTime {
        HotkeyMonitor.KeyTime(seconds: seconds, unit: unit)
    }

    @Test func aRecentNanosecondStampReadsOnTheUptimeClock() {
        #expect(
            HotkeyMonitor.uptime(of: 998 * 1_000_000_000, at: Self.now, timebase: Self.appleSilicon)
                == Self.time(998, .nanoseconds))
        #expect(
            HotkeyMonitor.uptime(of: Self.now, at: Self.now, timebase: Self.appleSilicon)
                == Self.time(1000, .nanoseconds))
    }

    @Test func aRecentHostTickStampReadsOnTheUptimeClock() {
        #expect(
            HotkeyMonitor.uptime(of: 23_952_000_000, at: Self.now, timebase: Self.appleSilicon)
                == Self.time(998, .hostTicks))
        #expect(
            HotkeyMonitor.uptime(of: 24_000_000_000, at: Self.now, timebase: Self.appleSilicon)
                == Self.time(1000, .hostTicks))
    }

    @Test func onAMacWhoseTickIsANanosecondBothReadingsAgree() {
        let intel = HotkeyMonitor.Timebase(numer: 1, denom: 1)
        #expect(
            HotkeyMonitor.uptime(of: 998 * 1_000_000_000, at: Self.now, timebase: intel)
                == Self.time(998, .nanoseconds))
    }

    @Test(arguments: offWindow)
    func aStampOutsideTheWindowEitherWayGetsNoTime(_ stamp: UInt64) {
        #expect(HotkeyMonitor.uptime(of: stamp, at: Self.now, timebase: Self.appleSilicon) == nil)
    }

    @Test func justAfterBootAStampInTheWindowBothWaysTakesTheEarlierReading() {
        let reading = HotkeyMonitor.uptime(
            of: 96_000_000, at: 5 * 1_000_000_000, timebase: Self.appleSilicon)
        #expect(reading == Self.time(0.096, .nanoseconds))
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

    @Test func awaazsOwnKeyWhileThePushToTalkKeyIsHeldIsNoOtherKey() async throws {
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: PersonKeys())
        let edges = monitor.untappedEdges()
        let fn = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: true))
        fn.type = .flagsChanged
        fn.flags = .maskSecondaryFn
        monitor.handle(type: .flagsChanged, event: fn)
        let paste = try keyDown(tagged: true)
        paste.flags = .maskCommand
        monitor.handle(type: .keyDown, event: paste)
        monitor.handle(type: .keyDown, event: try keyDown(tagged: false))
        monitor.stop()
        var delivered: [KeyEdge] = []
        for await edge in edges {
            delivered.append(edge)
        }
        guard case .down = delivered.first else {
            Issue.record("the key going down was not the first edge: \(delivered)")
            return
        }
        #expect(Array(delivered.dropFirst()) == [.otherKey])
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
