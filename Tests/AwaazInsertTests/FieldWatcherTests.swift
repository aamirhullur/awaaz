import AwaazCore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import AwaazInsert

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
    let clock = FakeInputClock()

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

    func readBack(_ watcher: FieldWatcher, take: UUID = UUID()) async throws {
        watcher.watch(receipt(), take: take)
        clock.advance(by: FieldWatchEngine.readBackWait)
        try #require(await eventually { field.countReads > 0 })
        try await polledAgain()
    }

    // ADR 0013 D314
    func polledAgain() async throws {
        let reads = field.countReads
        try #require(await eventually { field.countReads > reads + 2 })
    }

    @MainActor func mainQueueRan() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @Test @MainActor func watchesOnItsOwnThreadAndDeliversOnTheMainActor() async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        let take = UUID()
        field.insert("Hello there.", at: 4)
        try await readBack(watcher, take: take)
        clock.press()
        field.replace(10..<15, with: "there")
        field.replace(4..<5, with: "J")
        try await polledAgain()
        // ADR 0005 D178
        watcher.takeWillStart()
        try await polledAgain()
        await mainQueueRan()
        #expect(delivered.all.isEmpty)
        field.delete(0..<16)
        let arrived = await eventually { !delivered.all.isEmpty }
        #expect(arrived)
        let result = try #require(delivered.all.first)
        #expect(result.take == take)
        #expect(result.final == "Jello there.")
        #expect(result.ending == .fieldEmptied)
    }

    // ADR 0013 D457
    @Test @MainActor func anOwnWriteMovesTheWatchAcrossThreads() async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        defer { watcher.stop() }
        field.insert("Hello there.", at: 4)
        try await readBack(watcher)
        watcher.awaazWillWrite(pid: 42)
        try await polledAgain()
        field.insert("Oh. ", at: 0)
        try await polledAgain()
        field.delete(0..<20)
        let arrived = await eventually { !delivered.all.isEmpty }
        #expect(arrived)
        #expect(delivered.all.first?.final == "Hello there.")
    }

    @Test @MainActor func stoppingEndsEverythingWithoutAResult() async throws {
        let delivered = DeliveredResults()
        let watcher = watcher(delivered)
        field.insert("Hello there.", at: 4)
        try await readBack(watcher)
        watcher.stop()
        watcher.stop()
        watcher.takeWillStart()
        try #require(await eventually { watcher.isFinished })
        await mainQueueRan()
        #expect(delivered.all.isEmpty)
    }

    @Test func productionInitialiserBuildsWithoutWatchingAnything() {
        let watcher = FieldWatcher(keys: PersonKeys()) { _ in }
        watcher.stop()
    }
}
