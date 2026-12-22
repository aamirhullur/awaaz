import AwaazSpeakers
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import AwaazSpeakers

nonisolated final class FakeVoices: VoiceSorting, Sendable {
    struct Added: Equatable {
        let start: Double
        let end: Double
    }

    struct Failure: Error {}

    private struct State {
        var added: [Added] = []
        var silences: [Double] = []
        var offers: [Added] = []
        var heard: [(start: Double, end: Double, speaker: Int?)] = []
        var log: [String] = []
        var adding = 0
        var finishes = 0
        var cancellations = 0
        var addsHeld = false
        var heldAdds: [CheckedContinuation<Void, Never>] = []
        var finishHeld = false
        var heldFinish: CheckedContinuation<Void, Never>?
        var startupHeld = false
        var heldStartups: [DispatchSemaphore] = []
        var mainThreadStartups = 0
        var startUps = 0
    }

    private let state = Mutex(State())
    private let speakers: [Int?]
    private let centroids: [[Float]]
    private let speech: [TimeInterval]?
    private let failsAfter: Int?
    private let finishFails: Bool
    private let tellsVoices: Bool
    private let onCancel: @Sendable () -> Void

    init(
        speakers: [Int?] = [], centroids: [[Float]] = [], speech: [TimeInterval]? = nil,
        failsAfter: Int? = nil, finishFails: Bool = false, tellsVoices: Bool = false,
        onCancel: @escaping @Sendable () -> Void = {}
    ) {
        self.tellsVoices = tellsVoices
        self.speakers = speakers
        self.centroids = centroids
        self.speech = speech
        self.failsAfter = failsAfter
        self.finishFails = finishFails
        self.onCancel = onCancel
    }

    var added: [Added] { state.withLock { $0.added } }
    var silences: [Double] { state.withLock { $0.silences } }
    var offers: [Added] { state.withLock { $0.offers } }
    var log: [String] { state.withLock { $0.log } }
    var adding: Int { state.withLock { $0.adding } }
    var finishes: Int { state.withLock { $0.finishes } }
    var cancellations: Int { state.withLock { $0.cancellations } }
    var finishWaits: Bool { state.withLock { $0.heldFinish != nil } }
    var startingUp: Int { state.withLock { $0.heldStartups.count } }
    var mainThreadStartups: Int { state.withLock { $0.mainThreadStartups } }
    var startUps: Int { state.withLock { $0.startUps } }

    func startUp() -> FakeVoices {
        state.withLock { $0.startUps += 1 }
        guard !Thread.isMainThread else {
            state.withLock { $0.mainThreadStartups += 1 }
            Issue.record("speaker startup ran on the main thread, where it would block a press")
            return self
        }
        let gate = DispatchSemaphore(value: 0)
        let held = state.withLock { state -> Bool in
            guard state.startupHeld else { return false }
            guard !onSwiftPool else {
                Issue.record("a held speaker startup would hold a thread of the Swift pool")
                return false
            }
            state.heldStartups.append(gate)
            return true
        }
        guard held else { return self }
        if !gate.waitForRealWork() {
            Issue.record("a held speaker startup was never released")
        }
        state.withLock { $0.heldStartups.removeAll { $0 === gate } }
        return self
    }

    func add(_ samples: [Float], at start: TimeInterval) async throws {
        // ADR 0016 D25
        state.withLock {
            $0.offers.append(Added(start: start, end: start + Double(samples.count) / 16_000))
        }
        if samples.isEmpty {
            state.withLock {
                $0.silences.append(start)
                $0.heard.append((start, start, nil))
            }
            return
        }
        state.withLock { $0.adding += 1 }
        defer { state.withLock { $0.adding -= 1 } }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let held = state.withLock { state -> Bool in
                    guard state.addsHeld else { return false }
                    state.heldAdds.append(waiter)
                    return true
                }
                if !held { waiter.resume() }
            }
        } onCancel: {
            cancelled()
        }
        guard !Task.isCancelled else {
            state.withLock { $0.log.append("cancelled") }
            throw CancellationError()
        }
        if added.count == failsAfter {
            state.withLock { $0.log.append("failed") }
            throw Failure()
        }
        state.withLock {
            let end = start + Double(samples.count) / 16_000
            let speaker = speakers.indices.contains($0.added.count) ? speakers[$0.added.count] : nil
            $0.added.append(Added(start: start, end: end))
            $0.heard.append((start, end, speaker))
            $0.log.append("added")
        }
    }

    // ADR 0016 D25
    func voicesSoFar() async -> LiveVoices? {
        guard tellsVoices else { return nil }
        var live = LiveVoices()
        for heard in state.withLock({ $0.heard }) {
            live.take(Self.window(through: heard.end, from: heard.start, speaker: heard.speaker))
        }
        return live
    }

    static func window(
        through end: Double, from start: Double, speaker: Int?
    )
        -> WindowAnalysis
    {
        let offset = end - 10
        let weights = (0..<20).map { frame -> [Float] in
            let time = offset + Double(frame) * 0.5
            return (0..<3).map { local in
                local == 0 && speaker != nil && time + 0.5 > start && time < end ? 1 : 0
            }
        }
        let embeddings = speaker.map { speaker in
            [
                TimedEmbedding(
                    chunkIndex: 0, speakerIndex: 0, startFrame: 0, endFrame: 20, frameWeights: [],
                    startTime: 0, endTime: 0,
                    embedding256: (0..<3).map { $0 == speaker ? 1 : 0 }, rho128: [])
            ]
        }
        return WindowAnalysis(
            SegmentationOutput(
                logProbs: [], speakerWeights: [weights], numChunks: 1, numFrames: 20,
                numSpeakers: 3, chunkOffsets: [offset], frameDuration: 0.5),
            embeddings ?? [])
    }

    func finish() async throws -> SpeakerSorting {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let held = state.withLock { state -> Bool in
                    guard state.finishHeld else { return false }
                    state.heldFinish = waiter
                    return true
                }
                if !held { waiter.resume() }
            }
        } onCancel: {
            cancelled()
        }
        let added = state.withLock { state in
            state.finishes += 1
            return state.added
        }
        if finishFails { throw Failure() }
        let spans = zip(added, speakers).compactMap { piece, speaker in
            speaker.map { SpeakerSpan(start: piece.start, end: piece.end, speaker: $0) }
        }
        let voices = (spans.map(\.speaker).max() ?? -1) + 1
        let speech = (0..<voices).map { voice in
            spans.filter { $0.speaker == voice }.reduce(0) { $0 + $1.end - $1.start }
        }
        return SpeakerSorting(
            spans: spans, speech: self.speech ?? speech,
            centroids: (0..<voices).map { centroids.indices.contains($0) ? centroids[$0] : [] })
    }

    private func cancelled() {
        state.withLock { $0.cancellations += 1 }
        onCancel()
    }

    func holdAdds() {
        state.withLock { $0.addsHeld = true }
    }

    func releaseAdds() {
        let held = state.withLock { state in
            state.addsHeld = false
            defer { state.heldAdds.removeAll() }
            return state.heldAdds
        }
        for add in held { add.resume() }
    }

    func holdStartup() {
        state.withLock { $0.startupHeld = true }
    }

    func releaseStartup() {
        let held = state.withLock { state in
            state.startupHeld = false
            defer { state.heldStartups.removeAll() }
            return state.heldStartups
        }
        for gate in held { gate.signal() }
    }

    func releaseHolds() {
        releaseStartup()
        releaseAdds()
        releaseFinish()
    }

    func holdFinish() {
        state.withLock { $0.finishHeld = true }
    }

    func releaseFinish() {
        let held = state.withLock { state in
            state.finishHeld = false
            defer { state.heldFinish = nil }
            return state.heldFinish
        }
        held?.resume()
    }
}
