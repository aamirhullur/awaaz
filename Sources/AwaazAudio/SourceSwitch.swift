import AVFAudio
import AwaazCore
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
        private var seconds = 0.0

        var isFull: Bool { seconds >= SourceSwitch.longestHold - 1e-9 }

        mutating func append(_ buffer: CapturedBuffer) {
            buffers.append(buffer)
            seconds += buffer.seconds
            while buffers.count > 1 {
                let remaining = seconds - buffers[0].seconds
                guard remaining >= SourceSwitch.longestHold - 1e-9 else { break }
                buffers.removeFirst()
                seconds = remaining
            }
        }
    }

    private struct Next {
        let generation: Int
        var opened: Opened?
        var held = HeldAudio()
        var isHandingOver = false
    }

    private struct State {
        var live: Opened?
        var next: Next?
        var retiredTail = HeldAudio()
        var through: UInt64 = 0
        var opened = 0
        var isEnded = false

        var heading: Target? { next?.opened?.target ?? live?.target }

        mutating func claimHandOver() -> Bool {
            guard !isEnded, let next, next.opened != nil, !next.isHandingOver,
                let first = next.held.buffers.first,
                through >= first.time.hostTime || next.held.isFull
            else { return false }
            self.next?.isHandingOver = true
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
        let result = await Blocking.run(on: queue) { [self] in change(to: target) }
        try result.get()
    }

    func follow(_ target: Target?) {
        queue.async { [self] in
            _ = change(to: target)
        }
    }

    func stopFollowing() {
        state.withLock { $0.isEnded = true }
    }

    func end() async {
        stopFollowing()
        await Blocking.run(on: queue) { [self] in
            retire()
            output.finish()
        }
    }

    private func change(to target: Target?, reopening: Bool = false) -> Result<Void, CaptureError> {
        let (heading, isEnded) = state.withLock { ($0.heading, $0.isEnded) }
        guard !isEnded, reopening || target != heading else { return .success(()) }
        if reopening || target == nil {
            // ADR 0003 D185
            retire()
        } else {
            dropNext()
        }
        guard let target, state.withLock({ !$0.isEnded && target != $0.live?.target }) else {
            return .success(())
        }
        let began = ContinuousClock.now
        let generation = state.withLock { state -> Int in
            state.opened += 1
            state.next = Next(generation: state.opened)
            return state.opened
        }
        let source: any CaptureSource
        do throws(CaptureError) {
            source = try open(target)
            guard state.withLock({ !$0.isEnded }) else {
                state.withLock { $0.next = nil }
                return .success(())
            }
            try source.start(into: { [weak self] in self?.receive($0, from: generation) }) {
                [weak self] ending in
                self?.ended(ending, of: generation)
            }
        } catch {
            state.withLock { $0.next = nil }
            Log.audio.error(
                "\(self.name, privacy: .public) track could not open its source: \(error)")
            return .failure(error)
        }
        let opened = Opened(generation: generation, target: target, source: source, began: began)
        let takesOver = state.withLock { state -> Bool in
            state.next?.opened = opened
            return state.live == nil || state.claimHandOver()
        }
        if takesOver {
            handOver(to: generation)
        }
        return .success(())
    }

    private func handOver(to generation: Int) {
        let (old, next) = state.withLock { ($0.live, $0.next?.opened) }
        guard let next, next.generation == generation else { return }
        old?.source.stop()
        state.withLock { state in
            let held = state.next?.held.buffers ?? []
            state.live = next
            state.next = nil
            forward(tailAnd: held, in: &state)
        }
        Log.audio.notice(
            "\(self.name, privacy: .public) track \(old == nil ? "opened" : "switched", privacy: .public) its source in \(ContinuousClock.now - next.began, privacy: .public)"
        )
    }

    private func dropNext() {
        let dropped = state.withLock { state -> (any CaptureSource)? in
            defer { state.next = nil }
            return state.next?.opened?.source
        }
        dropped?.stop()
    }

    private func retireNext(_ next: Opened) {
        next.source.stop()
        state.withLock { state in
            let buffers = state.retiredTail.buffers + (state.next?.held.buffers ?? [])
            state.next = nil
            state.retiredTail = HeldAudio()
            for buffer in Self.ordered(buffers) {
                state.retiredTail.append(buffer)
            }
        }
    }

    private func retire() {
        if let next = state.withLock({ $0.next?.opened }) {
            handOver(to: next.generation)
        }
        state.withLock { $0.live?.source }?.stop()
        state.withLock { state in
            state.live = nil
            forward(tailAnd: [], in: &state)
        }
    }

    private static func ordered(_ buffers: [CapturedBuffer]) -> [CapturedBuffer] {
        buffers.sorted { $0.time.hostTime < $1.time.hostTime }
    }

    private func forward(tailAnd held: [CapturedBuffer], in state: inout State) {
        for buffer in Self.ordered(state.retiredTail.buffers + held) {
            forward(buffer, in: &state)
        }
        state.retiredTail = HeldAudio()
    }

    private func receive(_ buffer: CapturedBuffer, from generation: Int) {
        let next = state.withLock { state -> Int? in
            if generation == state.live?.generation {
                forward(buffer, in: &state)
            } else if generation == state.next?.generation, buffer.time.isHostTimeValid {
                state.next?.held.append(buffer)
            } else {
                return nil
            }
            return state.claimHandOver() ? state.next?.generation : nil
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
            let (live, next) = state.withLock { state in
                state.isEnded ? (nil, nil) : (state.live, state.next?.opened)
            }
            let what = ending == .gone ? "went away" : "changed rate"
            if let live, live.generation == generation {
                Log.audio.notice(
                    "\(self.name, privacy: .public) track's source \(what, privacy: .public), \(next == nil ? "opening it again" : "the next one takes over now", privacy: .public)"
                )
                if let next {
                    handOver(to: next.generation)
                } else {
                    _ = change(to: live.target, reopening: true)
                }
            } else if let next, next.generation == generation {
                Log.audio.notice(
                    "\(self.name, privacy: .public) track's next source \(what, privacy: .public) before it took over, opening it again"
                )
                retireNext(next)
                _ = change(to: next.target)
            }
        }
    }
}
