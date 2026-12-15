import AwaazMeetings
import AwaazSpeakers
import AwaazTestSupport
import Dispatch
import Foundation
import Synchronization
import Testing

@testable import Awaaz

// ADR 0016 D21
// ADR 0013 D431
@MainActor @Suite struct SpeakerWorkerTests {
    private nonisolated final class BusyCores: Sendable {
        let count = ProcessInfo.processInfo.activeProcessorCount
        private let running = Atomic<Int>(0)
        private let elsewhere = Atomic<Int>(0)
        private let done = Atomic<Bool>(false)

        var spinning: Int { running.load(ordering: .sequentiallyConsistent) }
        var spinningAtAnotherQoS: Int { elsewhere.load(ordering: .sequentiallyConsistent) }

        // ADR 0013 D439
        // ADR 0013 D440
        init(at qos: DispatchQoS.QoSClass) {
            let sender = qos_class_self()
            _ = pthread_set_qos_class_self_np(qos.rawValue, 0)
            defer { _ = pthread_set_qos_class_self_np(sender, 0) }
            for _ in 0..<count {
                DispatchQueue.global(qos: qos).async(
                    qos: DispatchQoS(qosClass: qos, relativePriority: 0), flags: .enforceQoS
                ) { [self] in
                    if DispatchQoS.QoSClass(rawValue: qos_class_self()) != qos {
                        elsewhere.wrappingAdd(1, ordering: .sequentiallyConsistent)
                    }
                    running.wrappingAdd(1, ordering: .sequentiallyConsistent)
                    while !done.load(ordering: .relaxed) {}
                    running.wrappingSubtract(1, ordering: .sequentiallyConsistent)
                }
            }
        }

        func stop() { done.store(true, ordering: .sequentiallyConsistent) }
    }

    private final class Heard {
        var first = false
    }

    private func pieces(_ count: Int, seconds: Double, from start: Double = 0) -> [PieceQueue.Piece]
    {
        (0..<count).map { index in
            PieceQueue.Piece(
                track: .call, start: start + Double(index) * seconds,
                samples: Array(repeating: 0.1, count: Int(seconds * 16_000)), duration: seconds,
                level: 0.1)
        }
    }

    private func sort(
        _ pieces: [PieceQueue.Piece], speakers: Int?
    ) async -> (sorting: SpeakerSorting?, voices: FakeVoices) {
        let voices = FakeVoices(speakers: Array(repeating: speakers, count: pieces.count))
        voices.holdStartup()
        let worker = SpeakerWorker(voices: { voices.startUp() })
        for piece in pieces { worker.offer(piece) }
        voices.releaseStartup()
        let sorting = await worker.awaitSorting(
            until: TestClock().deadline(after: SpeakerWorker.finishBudget))
        return (sorting, voices)
    }

    @Test func twoMinutesOfCallArrivingWhileTheModelsLoadAreAllSorted() async throws {
        let call = pieces(20, seconds: 6)
        let (sorting, voices) = await sort(call, speakers: 0)
        #expect(sorting?.spans.count == 20)
        #expect(voices.added.map(\.start) == call.map(\.start))
        #expect(voices.finishes == 1)
    }

    @Test func pastTheBacklogLimitOnlyTheOldestPiecesAreDropped() async throws {
        let call = pieces(Int(PieceQueue.limit / 10) + 3, seconds: 10)
        let (sorting, voices) = await sort(call, speakers: 0)
        #expect(voices.added.map(\.start) == call.dropFirst(3).map(\.start))
        #expect(sorting?.spans.isEmpty == false)
        #expect(voices.finishes == 1)
    }

    @Test func piecesOfferedAfterTheWorkerCaughtUpAreStillFed() async throws {
        let call = pieces(3, seconds: 6)
        let voices = FakeVoices(speakers: [0, 0, 0])
        let worker = SpeakerWorker(voices: { voices.startUp() })
        for (index, piece) in call.enumerated() {
            worker.offer(piece)
            try #require(await eventually { voices.added.count == index + 1 })
            #expect(worker.canFinish)
        }
        let sorting = await worker.awaitSorting(
            until: TestClock().deadline(after: SpeakerWorker.finishBudget))
        #expect(sorting?.spans.count == 3)
        #expect(voices.added.map(\.start) == call.map(\.start))
        #expect(voices.finishes == 1)
    }

    @Test func aPieceOfferedOnceStopClosedTheBacklogIsNeverFed() async throws {
        let call = pieces(2, seconds: 6)
        let voices = FakeVoices(speakers: [0, 0])
        voices.holdAdds()
        defer { voices.releaseHolds() }
        let worker = SpeakerWorker(voices: { voices.startUp() })
        worker.offer(call[0])
        try #require(await eventually { voices.adding == 1 })
        let clock = TestClock()
        let sorting = Task {
            await worker.awaitSorting(
                until: clock.deadline(after: SpeakerWorker.finishBudget))
        }
        try #require(await eventually { clock.sleeping == 1 })
        worker.offer(call[1])
        voices.releaseAdds()
        #expect(await sorting.value?.spans.count == 1)
        #expect(voices.added.map(\.start) == [call[0].start])
    }

    nonisolated static let busyChildKey = "AWAAZ_SPEAKER_BUSY_CORES_CHILD"
    nonisolated static let busyMarker = "busy cores check done"

    // ADR 0016 D30
    // ADR 0013 D437
    @Test func theFirstVoicesArriveWhileEveryCoreIsBusyAtDefaultQoS() async throws {
        guard ProcessInfo.processInfo.environment[Self.busyChildKey] == nil else { return }
        let child = try await TestingHelper.run(
            filter: "runsTheBusyCoresCheck", adding: [Self.busyChildKey: "1"],
            within: realWorkGiveUp * 2 + .seconds(60))
        #expect(child.succeeded, "\(child.report)")
        #expect(child.errors.contains(Self.busyMarker), "never finished: \(child.report)")
    }

    @Test func runsTheBusyCoresCheck() async throws {
        guard ProcessInfo.processInfo.environment[Self.busyChildKey] != nil else { return }
        // ADR 0013 D439
        try #require(pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0) == 0)
        let busy = BusyCores(at: .default)
        defer { busy.stop() }
        try #require(await eventually { busy.spinning == busy.count })
        try #require(busy.spinningAtAnotherQoS == 0, "a spinner ran above or below default QoS")
        let voices = FakeVoices(speakers: [0], tellsVoices: true)
        let worker = SpeakerWorker(voices: { voices.startUp() })
        let heard = Heard()
        let listening = Task {
            for await _ in worker.heard {
                heard.first = true
                return
            }
        }
        defer { listening.cancel() }
        worker.offer(pieces(1, seconds: 10)[0])
        #expect(await eventually { heard.first })
        worker.cancel()
        FileHandle.standardError.write(Data((Self.busyMarker + "\n").utf8))
    }
}
