import AwaazMeetings
import AwaazSpeakers
import AwaazTestSupport
import Dispatch
import Testing

@testable import Awaaz

// ADR 0016 D21
// ADR 0013 D431
@MainActor @Suite struct SpeakerWorkerTests {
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
        let worker = SpeakerWorker(voices: { voices.startUp() }, qos: .userInitiated)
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
        let worker = SpeakerWorker(voices: { voices.startUp() }, qos: .userInitiated)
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
        let worker = SpeakerWorker(voices: { voices.startUp() }, qos: .userInitiated)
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
}
