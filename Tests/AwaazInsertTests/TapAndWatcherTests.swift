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
        let seen = await onTapThread {
            guard let source = CGEventSource(stateID: .hidSystemState),
                let delete = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: true)
            else { return false }
            delete.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
            monitor.handle(type: .keyDown, event: delete)
            return true
        }
        #expect(seen)
        let end = field.text.utf16.count
        field.delete((end - 1)..<end)
        try await polledAgain()
        let result = try await sent(delivered)
        #expect(result.final == "Hello :smile: to Edn")
        #expect(result.isAllUser)
    }
}
