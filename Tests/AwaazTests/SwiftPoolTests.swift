import AwaazCore
import AwaazTestSupport
import Dispatch
import Testing

// ADR 0012 D65
@Suite nonisolated struct SwiftPoolTests {
    struct Failure: Error {}

    @concurrent private static func inConcurrent() async -> Bool { onSwiftPool }

    @concurrent private static func inBlocking() async -> Bool {
        await Blocking.run { onSwiftPool }
    }

    // ADR 0012 D76
    @concurrent private static func inSyncFromThePool() async -> Bool {
        DispatchQueue(label: "com.razah.awaaz.tests.sync").sync { onSwiftPool }
    }

    @Test func aConcurrentFunctionRunsOnThePool() async {
        #expect(await Self.inConcurrent())
    }

    // ADR 0012 D76
    @Test func aDispatchSyncFromThePoolStillHoldsThePool() async {
        #expect(
            await Self.inSyncFromThePool(),
            "a sync on a queue of its own runs on the pool thread that asked, as a GRDB write does")
    }

    @MainActor @Test func theMainActorIsNotThePool() {
        #expect(!onSwiftPool)
    }

    // ADR 0012 D76
    @MainActor @Test func aDispatchSyncFromTheMainActorIsNotThePool() {
        #expect(!DispatchQueue(label: "com.razah.awaaz.tests.sync").sync { onSwiftPool })
    }

    @Test func aDispatchGlobalQueueIsNotThePool() async {
        let onPool = await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: onSwiftPool) }
        }
        #expect(!onPool)
    }

    @Test func blockingWorkLeavesThePool() async {
        #expect(await Self.inBlocking() == false)
    }

    @Test func blockingWorkRunsOnTheQueueItIsGivenAndPassesItsError() async {
        let queue = DispatchQueue(label: "com.razah.awaaz.tests.blocking")
        let key = DispatchSpecificKey<Bool>()
        queue.setSpecific(key: key, value: true)
        let onQueue = await Blocking.run(on: queue) { DispatchQueue.getSpecific(key: key) == true }
        #expect(onQueue)
        await #expect(throws: Failure.self) {
            try await Blocking.run(on: queue) { () throws -> Int in throw Failure() }
        }
    }
}
