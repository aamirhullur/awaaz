import AwaazSpeakers
import Foundation
import Synchronization

nonisolated final class FakeVoices: VoiceSorting, Sendable {
    struct Added: Equatable {
        let start: Double
        let end: Double
    }

    struct Failure: Error {}

    private struct State {
        var added: [Added] = []
        var log: [String] = []
        var adding = 0
        var finishes = 0
        var addsHeld = false
        var heldAdds: [CheckedContinuation<Void, Never>] = []
        var finishHeld = false
        var heldFinish: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())
    private let speakers: [Int?]
    private let addFails: Bool
    private let finishFails: Bool

    init(speakers: [Int?] = [], addFails: Bool = false, finishFails: Bool = false) {
        self.speakers = speakers
        self.addFails = addFails
        self.finishFails = finishFails
    }

    var added: [Added] { state.withLock { $0.added } }
    var log: [String] { state.withLock { $0.log } }
    var adding: Int { state.withLock { $0.adding } }
    var finishes: Int { state.withLock { $0.finishes } }
    var finishWaits: Bool { state.withLock { $0.heldFinish != nil } }

    func add(_ samples: [Float], at start: TimeInterval) async throws {
        state.withLock { $0.adding += 1 }
        defer { state.withLock { $0.adding -= 1 } }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let held = state.withLock { state -> Bool in
                guard state.addsHeld else { return false }
                state.heldAdds.append(waiter)
                return true
            }
            if !held { waiter.resume() }
        }
        guard !Task.isCancelled else {
            state.withLock { $0.log.append("cancelled") }
            throw CancellationError()
        }
        if addFails {
            state.withLock { $0.log.append("failed") }
            throw Failure()
        }
        state.withLock {
            $0.added.append(Added(start: start, end: start + Double(samples.count) / 16_000))
            $0.log.append("added")
        }
    }

    func finish() async throws -> SpeakerSorting {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let held = state.withLock { state -> Bool in
                guard state.finishHeld else { return false }
                state.heldFinish = waiter
                return true
            }
            if !held { waiter.resume() }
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
            spans: spans, speech: speech, centroids: Array(repeating: [], count: voices))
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
