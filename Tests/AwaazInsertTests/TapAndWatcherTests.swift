import AwaazCore
import CoreGraphics
import Foundation
import Testing

@testable import AwaazHotkey
@testable import AwaazInsert

// ADR 0013 D315
@Suite struct TapAndWatcherTests {
    let field = FakeField(text: "Hi. ")
    let clock = FakeInputClock(now: ProcessInfo.processInfo.systemUptime)
    let pasted = "Hello :smile: to Edne"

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

    func polledAgain() async throws {
        let reads = field.countReads
        try #require(await eventually { field.countReads > reads + 1 })
    }

    static func ticks(atUptime uptime: Double) -> UInt64 {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return UInt64(uptime * 1e9 * Double(timebase.denom) / Double(timebase.numer))
    }

    func personsKey(
        _ monitor: HotkeyMonitor, wentDownAt ticks: UInt64, repeating: Bool = false
    ) async -> Bool {
        await onTapThread {
            guard let source = CGEventSource(stateID: .hidSystemState),
                let key = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: true)
            else { return false }
            key.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
            key.timestamp = ticks
            monitor.handle(type: .keyDown, event: key)
            return true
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

    @Test @MainActor func awaazsCommandVReachingTheTapAfterTheWatchBeganIsNeverThePersons()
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
                monitor.handle(type: event.type, event: event)
            }
            return events.count
        }
        #expect(seen == 2)
        try await readBack()
        let smile = try #require(field.range(of: ":smile:"))
        field.replace(smile, with: "\u{FFFC}")
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello \u{FFFC} to Edne")
        #expect(!result.isAllUser)
    }

    @Test @MainActor func aHeldKeysRepeatReachingTheTapBeforeTheEditMakesItThePersons()
        async throws
    {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: clock.keys)
        try await paste(into: watcher)
        try await readBack()
        #expect(await personsKey(monitor, wentDownAt: mach_absolute_time(), repeating: true))
        let end = field.text.utf16.count
        field.delete((end - 1)..<end)
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello :smile: to Edn")
        #expect(result.isAllUser)
    }

    @Test @MainActor func aKeyPressedBeforeThePasteWhoseCallbackRunsLateIsNotThePersons()
        async throws
    {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: clock.keys)
        let wentDown = Self.ticks(atUptime: clock.now - 0.2)
        try await paste(into: watcher)
        try await readBack()
        #expect(await personsKey(monitor, wentDownAt: wentDown))
        let smile = try #require(field.range(of: ":smile:"))
        field.replace(smile, with: "\u{FFFC}")
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello \u{FFFC} to Edne")
        #expect(!result.isAllUser)
    }
}
