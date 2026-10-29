import AwaazCore
import Foundation
import Synchronization
import Testing

@testable import AwaazInsert

/// Results the watcher delivered on the main actor.
@MainActor final class DeliveredResults: Sendable {
    private let results = Mutex<[FieldWatchResult]>([])

    nonisolated var all: [FieldWatchResult] {
        results.withLock { $0 }
    }

    func append(_ result: FieldWatchResult) {
        MainActor.assertIsolated()
        results.withLock { $0.append(result) }
    }
}

@Suite struct FieldWatcherTests {
    let field = FakeField(text: "Hi. ")
    let clock = FakeInputClock(live: true)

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

    func receipt() -> Receipt {
        Receipt(
            appName: "Notes", bundleID: "com.apple.Notes", text: "Hello there.",
            anchorCaret: 16, pid: 42)
    }

    @Test @MainActor func watchesOnItsOwnThreadAndDeliversOnTheMainActor() async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let take = UUID()
        field.insert("Hello there.", at: 4)
        watcher.watch(receipt(), take: take)
        // The read-back waits half a second for an app that sends nothing.
        try await Task.sleep(for: .milliseconds(700))
        clock.press()
        field.replace(10..<15, with: "there")
        field.replace(4..<5, with: "J")
        try await Task.sleep(for: .milliseconds(100))
        // The next take's hotkey in the same field leaves the watch going; the send ends it.
        watcher.takeWillStart()
        try await Task.sleep(for: .milliseconds(100))
        #expect(delivered.all.isEmpty)
        field.delete(0..<16)
        let arrived = await eventually { !delivered.all.isEmpty }
        #expect(arrived)
        let result = try #require(delivered.all.first)
        #expect(result.take == take)
        #expect(result.final == "Jello there.")
        #expect(result.ending == .fieldEmptied)
    }

    @Test @MainActor func anOwnWriteMovesTheWatchAcrossThreads() async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        field.insert("Hello there.", at: 4)
        watcher.watch(receipt(), take: UUID())
        try await Task.sleep(for: .milliseconds(700))
        watcher.awaazWillWrite(pid: 42)
        try await Task.sleep(for: .milliseconds(20))
        field.insert("Oh. ", at: 0)
        try await Task.sleep(for: .milliseconds(100))
        field.delete(0..<20)
        let arrived = await eventually { !delivered.all.isEmpty }
        #expect(arrived)
        #expect(delivered.all.first?.final == "Hello there.")
    }

    @Test @MainActor func stoppingEndsEverythingWithoutAResult() async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        field.insert("Hello there.", at: 4)
        watcher.watch(receipt(), take: UUID())
        try await Task.sleep(for: .milliseconds(700))
        watcher.stop()
        watcher.stop()
        watcher.takeWillStart()
        try await Task.sleep(for: .milliseconds(100))
        #expect(delivered.all.isEmpty)
    }

    @Test func productionInitialiserBuildsWithoutWatchingAnything() {
        let watcher = FieldWatcher { _ in }
        watcher.stop()
    }
}
