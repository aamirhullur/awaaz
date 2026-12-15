import AwaazCore
import AwaazTestSupport
import CoreGraphics
import Foundation
import Testing

@testable import AwaazHotkey
@testable import AwaazInsert

// ADR 0013 D398
@Suite struct TapAndWatcherTests {
    let field = FakeField(text: "Hi. ")
    let clock = FakeInputClock(now: ProcessInfo.processInfo.systemUptime)
    let pasted = "Hello :smile: to Etme"

    func watcher(_ delivered: DeliveredResults) -> FieldWatcher {
        let field = field
        return FieldWatcher(
            system: {
                let system = FakeWatchSystem(focused: field)
                system.notifies = false
                return system
            }, clock: clock, interval: 0.02,
            onResult: { delivered.append($0) })
    }

    func paste(into watcher: FieldWatcher) async throws {
        watcher.awaazWillWrite(pid: 42)
        field.insert(pasted, at: 4)
        watcher.watch(
            Receipt(
                appName: "Slack", bundleID: "com.tinyspeck.slackmacgap", text: pasted,
                anchorCaret: 4 + pasted.utf16.count, pid: 42),
            take: UUID())
        try #require(await eventually { clock.keys.isWatched })
    }

    func readBack() async throws {
        clock.advance(by: FieldWatchEngine.readBackWait)
        try #require(await eventually { field.countReads > 0 })
        try await polledAgain()
    }

    // ADR 0013 D314
    func polledAgain() async throws {
        let reads = field.countReads
        try #require(await eventually { field.countReads > reads + 2 })
    }

    func personsKey(
        _ monitor: HotkeyMonitor, wentDownAt stamp: UInt64, repeating: Bool = false
    ) async {
        await onTapThread {
            var key = HotkeyMonitor.TapEvent(type: .keyDown, keyCode: 51, timestamp: stamp)
            key.isAutorepeat = repeating
            monitor.handle(key)
        }
    }

    func onTapThread<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            Thread { done.resume(returning: body()) }.start()
        }
    }

    func sent(_ delivered: DeliveredResults) async throws -> FieldWatchResult {
        field.delete(0..<field.text.utf16.count)
        try #require(await eventually { !delivered.all.isEmpty })
        #expect(await eventually { !clock.keys.isWatched })
        return try #require(delivered.all.first)
    }

    @Test(arguments: EventStamp.allCases) @MainActor
    func awaazsCommandVReachingTheTapAfterTheWatchBeganIsNeverThePersons(
        _ stamp: EventStamp
    )
        async throws
    {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: clock.keys)
        try await paste(into: watcher)
        let seen = await onTapThread {
            let events = (try? SystemKeyEvents.events(for: .commandV, in: nil)) ?? []
            for event in events {
                event.timestamp = stamp.at(uptime: ProcessInfo.processInfo.systemUptime)
                monitor.handle(HotkeyMonitor.TapEvent(event, type: event.type))
            }
            return events.count
        }
        #expect(seen == 2)
        try await readBack()
        let smile = try #require(field.range(of: ":smile:"))
        field.replace(smile, with: "\u{FFFC}")
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello \u{FFFC} to Etme")
        #expect(!result.isAllUser)
    }

    @Test(arguments: EventStamp.allCases) @MainActor
    func aHeldKeysRepeatReachingTheTapBeforeTheEditMakesItThePersons(
        _ stamp: EventStamp
    )
        async throws
    {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: clock.keys)
        try await paste(into: watcher)
        try await readBack()
        let wentDown = stamp.at(uptime: ProcessInfo.processInfo.systemUptime)
        await personsKey(monitor, wentDownAt: wentDown, repeating: true)
        let end = field.text.utf16.count
        field.delete((end - 1)..<end)
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello :smile: to Etm")
        #expect(result.isAllUser)
    }

    @Test(arguments: EventStamp.allCases) @MainActor
    func aKeyPressedBeforeThePasteWhoseCallbackRunsLateIsNotThePersons(
        _ stamp: EventStamp
    )
        async throws
    {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: clock.keys)
        let wentDown = stamp.at(uptime: clock.now - 0.2)
        try await paste(into: watcher)
        try await readBack()
        await personsKey(monitor, wentDownAt: wentDown)
        let smile = try #require(field.range(of: ":smile:"))
        field.replace(smile, with: "\u{FFFC}")
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello \u{FFFC} to Etme")
        #expect(!result.isAllUser)
    }

    @Test(arguments: [
        0, EventStamp.nanoseconds.at(uptime: ProcessInfo.processInfo.systemUptime + 3600),
    ])
    @MainActor func aKeyStampedOnNeitherClockIsNoInput(_ timestamp: UInt64) async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: clock.keys)
        try await paste(into: watcher)
        try await readBack()
        await personsKey(monitor, wentDownAt: timestamp)
        let smile = try #require(field.range(of: ":smile:"))
        field.replace(smile, with: "\u{FFFC}")
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello \u{FFFC} to Etme")
        #expect(!result.isAllUser)
    }

    @Test(arguments: EventStamp.allCases)
    func aPersonsKeyEventIsRecordedAtTheTimeTheTapReadsFromIt(_ stamp: EventStamp) throws {
        let keys = PersonKeys()
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: keys)
        let wentDown = ProcessInfo.processInfo.systemUptime - 2
        let events = try SystemKeyEvents.events(for: .delete, in: nil)
        for event in events {
            event.setIntegerValueField(.eventSourceUserData, value: 0)
            event.timestamp = stamp.at(uptime: wentDown)
            monitor.handle(HotkeyMonitor.TapEvent(event, type: event.type))
        }
        #expect(keys.downs == 1)
        #expect(abs(keys.lastDown - wentDown) < 0.001)
    }
}
