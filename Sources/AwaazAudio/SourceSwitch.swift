import AVFAudio
import Synchronization
import os

// ADR 0003 D184
final class SourceSwitch<Target: Equatable & Sendable>: Sendable {
    typealias Opener = @Sendable (Target) throws(CaptureError) -> any CaptureSource

    private struct Opened {
        let generation: Int
        let target: Target
        let source: any CaptureSource
        let began: ContinuousClock.Instant
    }

    private struct HeldAudio {
        private(set) var buffers: [CapturedBuffer] = []
        private(set) var seconds = 0.0

        mutating func append(_ buffer: CapturedBuffer, keeping longest: Double) {
            buffers.append(buffer)
            seconds += Self.duration(buffer)
            while buffers.count > 1 {
                let remaining = seconds - Self.duration(buffers[0])
                guard remaining >= longest - 1e-9 else { break }
                buffers.removeFirst()
                seconds = remaining
            }
        }

        private static func duration(_ buffer: CapturedBuffer) -> Double {
            Double(buffer.buffer.frameLength) / buffer.buffer.format.sampleRate
        }
    }

    private struct State {
        var live: Opened?
        var incoming: Opened?
        var waiting: Int?
        var held = HeldAudio()
        var retiredTail = HeldAudio()
        var isHandingOver = false
        var through: UInt64 = 0
        var opened = 0
        var isEnded = false

        var heading: Target? { incoming?.target ?? live?.target }

        mutating func claimHandOver(holding longest: Double) -> Bool {
            guard !isEnded, incoming != nil, !isHandingOver, let first = held.buffers.first else {
                return false
            }
            guard through >= first.time.hostTime || held.seconds >= longest - 1e-9 else {
                return false
            }
            isHandingOver = true
            return true
        }
    }

    // ADR 0003 D205
    private static var longestHold: Double { 0.5 }

    private let name: String
    private let output: CaptureStream
    private let open: Opener
    private let queue: DispatchQueue
    private let state = Mutex(State())

    init(_ name: String, into output: CaptureStream, open: @escaping Opener) {
        self.name = name
        self.output = output
        self.open = open
        queue = DispatchQueue(label: "com.razah.awaaz.audio.track.\(name)", qos: .userInitiated)
    }

    func begin(on target: Target?) async throws(CaptureError) {
        let result = await withCheckedContinuation {
            (done: CheckedContinuation<Result<Void, CaptureError>, Never>) in
            queue.async { [self] in
                done.resume(returning: change(to: target, reopening: false))
            }
        }
        try result.get()
    }

    func follow(_ target: Target?) {
        queue.async { [self] in
            _ = change(to: target, reopening: false)
        }
    }

    func stopFollowing() {
        state.withLock { $0.isEnded = true }
    }

    func end() async {
        stopFollowing()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { [self] in
                retire()
                output.finish()
                done.resume()
            }
        }
    }

    private func change(to target: Target?, reopening: Bool) -> Result<Void, CaptureError> {
        let (heading, isEnded) = state.withLock { ($0.heading, $0.isEnded) }
        guard !isEnded, reopening || target != heading else { return .success(()) }
        if reopening || target == nil {
            // ADR 0003 D185
            retire()
        } else {
            dropIncoming()
        }
        guard let target, state.withLock({ !$0.isEnded && target != $0.live?.target }) else {
            return .success(())
        }
        let began = ContinuousClock.now
        let generation = state.withLock { state -> Int in
            state.opened += 1
            state.waiting = state.opened
            state.held = HeldAudio()
            return state.opened
        }
        let source: any CaptureSource
        do throws(CaptureError) {
            source = try open(target)
            guard state.withLock({ !$0.isEnded }) else {
                state.withLock { $0.waiting = nil }
                return .success(())
            }
            try source.start(into: { [weak self] in self?.receive($0, from: generation) }) {
                [weak self] ending in
                self?.ended(ending, of: generation)
            }
        } catch {
            state.withLock { state in
                state.waiting = nil
                state.held = HeldAudio()
            }
            Log.audio.error(
                "\(self.name, privacy: .public) track could not open its source: \(error)")
            return .failure(error)
        }
        let opened = Opened(generation: generation, target: target, source: source, began: began)
        let (isFirst, handsOver) = state.withLock { state -> (Bool, Bool) in
            state.incoming = opened
            guard state.live != nil else {
                promote(in: &state)
                return (true, false)
            }
            return (false, state.claimHandOver(holding: Self.longestHold))
        }
        if isFirst {
            Log.audio.notice(
                "\(self.name, privacy: .public) track opened its source in \(ContinuousClock.now - began, privacy: .public)"
            )
        } else if handsOver {
            handOver(to: generation)
        }
        return .success(())
    }

    private func handOver(to generation: Int) {
        guard
            let old = state.withLock({ state in
                state.incoming?.generation == generation ? state.live : nil
            })
        else { return }
        old.source.stop()
        let began = state.withLock { state -> ContinuousClock.Instant? in
            guard let incoming = state.incoming, incoming.generation == generation else {
                return nil
            }
            promote(in: &state)
            return incoming.began
        }
        if let began {
            Log.audio.notice(
                "\(self.name, privacy: .public) track switched its source in \(ContinuousClock.now - began, privacy: .public)"
            )
        }
    }

    private func promote(in state: inout State) {
        state.live = state.incoming
        state.incoming = nil
        state.waiting = nil
        state.isHandingOver = false
        forwardHeld(in: &state)
    }

    private func forwardHeld(in state: inout State) {
        for buffer in Self.ordered(state.retiredTail.buffers + state.held.buffers) {
            forward(buffer, in: &state)
        }
        state.held = HeldAudio()
        state.retiredTail = HeldAudio()
    }

    private static func ordered(_ buffers: [CapturedBuffer]) -> [CapturedBuffer] {
        buffers.sorted { $0.time.hostTime < $1.time.hostTime }
    }

    private func dropIncoming(retainingTail: Bool = false) {
        if retainingTail {
            state.withLock { $0.incoming?.source }?.stop()
        }
        let pending = state.withLock { state -> (any CaptureSource)? in
            defer {
                state.incoming = nil
                state.waiting = nil
                state.held = HeldAudio()
                state.isHandingOver = false
            }
            if retainingTail {
                let buffers = Self.ordered(state.retiredTail.buffers + state.held.buffers)
                state.retiredTail = HeldAudio()
                for buffer in buffers {
                    state.retiredTail.append(buffer, keeping: Self.longestHold)
                }
                return nil
            }
            return state.incoming?.source
        }
        pending?.stop()
    }

    private func retire() {
        if let incoming = state.withLock({ $0.incoming }) {
            handOver(to: incoming.generation)
        }
        state.withLock { $0.live?.source }?.stop()
        state.withLock { state in
            state.live = nil
            forwardHeld(in: &state)
        }
    }

    private func receive(_ buffer: CapturedBuffer, from generation: Int) {
        let next = state.withLock { state -> Int? in
            if generation == state.live?.generation {
                forward(buffer, in: &state)
            } else if generation == state.waiting, buffer.time.isHostTimeValid {
                state.held.append(buffer, keeping: Self.longestHold)
            } else {
                return nil
            }
            return state.claimHandOver(holding: Self.longestHold) ? state.incoming?.generation : nil
        }
        if let next {
            queue.async { [self] in handOver(to: next) }
        }
    }

    private func forward(_ buffer: CapturedBuffer, in state: inout State) {
        guard buffer.time.isHostTimeValid else {
            output.receive(buffer, from: .microphone)
            return
        }
        let end = buffer.end
        guard end > state.through else { return }
        let kept = buffer.dropping(before: state.through)
        state.through = end
        if let kept {
            output.receive(kept, from: .microphone)
        }
    }

    private func ended(_ ending: DeviceInput.Ending, of generation: Int) {
        queue.async { [self] in
            let (live, incoming) = state.withLock { state in
                state.isEnded ? (nil, nil) : (state.live, state.incoming)
            }
            let what = ending == .gone ? "went away" : "changed rate"
            if let live, live.generation == generation {
                if let incoming {
                    Log.audio.notice(
                        "\(self.name, privacy: .public) track's source \(what, privacy: .public), the next one takes over now"
                    )
                    handOver(to: incoming.generation)
                } else {
                    Log.audio.notice(
                        "\(self.name, privacy: .public) track's source \(what, privacy: .public), opening it again"
                    )
                    _ = change(to: live.target, reopening: true)
                }
            } else if let incoming, incoming.generation == generation {
                Log.audio.notice(
                    "\(self.name, privacy: .public) track's next source \(what, privacy: .public) before it took over, opening it again"
                )
                dropIncoming(retainingTail: true)
                _ = change(to: incoming.target, reopening: false)
            }
        }
    }
}
