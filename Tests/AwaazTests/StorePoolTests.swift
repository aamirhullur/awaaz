import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz

// ADR 0012 D75
@MainActor @Suite struct StorePoolTests {
    nonisolated final class Held: Sendable {
        let open = Mutex(true)
    }

    @concurrent nonisolated static func stillHeld(_ held: Held) async -> Bool {
        held.open.withLock { $0 }
    }

    @Test func aWriteHeldOpenLeavesTheSwiftPoolToEveryoneElse() async throws {
        try await TakeCoordinatorLearningTests().withRig { rig in
            let write = QuitTests.HeldWrite(in: rig.store)
            await write.started()
            let held = Held()
            let ran = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: .userInitiated).async {
                _ = ran.waitForRealWork()
                held.open.withLock { $0 = false }
                write.release()
            }
            for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
                rig.coordinator.learning.store = rig.store
            }
            await Task.yield()
            let whileHeld = await Self.stillHeld(held)
            ran.signal()
            #expect(
                whileHeld,
                "a task on the Swift pool ran only once the held write was let go: the learned rules' reads, one per core, held every thread of the pool while they waited for the store"
            )
            #expect(await write.failure() == nil)
        }
    }
}
