import Foundation
import Testing

@testable import AwaazSpeakers

@Suite struct SpeakerPassCancellationTests {
    @Test func aCancelledShortPieceDoesNotReachTheFeed() async throws {
        let held = HeldPass(models: URL.temporaryDirectory)
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await held.add([1], at: 0)
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
        #expect(await held.mostHeldSeconds == 0)
    }

    @Test func aCancelledEmptyFinishLeavesThePassOpen() async throws {
        let held = HeldPass(models: URL.temporaryDirectory)
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await held.finish()
        }
        guard case .failure(let error) = await stopped.result else {
            Issue.record("The cancelled finish succeeded")
            return
        }
        #expect(error is CancellationError)
        try await held.add([1], at: 0)
        #expect(await held.mostHeldSeconds > 0)
    }
}
