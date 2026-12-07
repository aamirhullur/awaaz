import Foundation

// ADR 0011 D385
final class CardHold {
    var ends: () -> Void = {}
    var isPointerOn = false {
        didSet {
            guard isPointerOn != oldValue else { return }
            if isPointerOn { pause() } else { run() }
        }
    }

    private var left: Duration?
    private var elapsed: (() -> Duration)?
    private var waiting: Task<Void, Never>?
    private let clock: any Clock<Duration>
    private let stopwatch: () -> () -> Duration

    init(clock: some Clock<Duration> = ContinuousClock()) {
        self.clock = clock
        stopwatch = {
            let start = clock.now
            return { start.duration(to: clock.now) }
        }
    }

    var isHolding: Bool { left != nil }

    func start(_ hold: Duration) {
        cancel()
        left = hold
        run()
    }

    func cancel() {
        waiting?.cancel()
        waiting = nil
        left = nil
        elapsed = nil
    }

    private func run() {
        guard let left, elapsed == nil, !isPointerOn else { return }
        elapsed = stopwatch()
        waiting = Task { [weak self, clock] in
            try? await clock.sleep(for: left)
            guard !Task.isCancelled, let self else { return }
            cancel()
            ends()
        }
    }

    private func pause() {
        guard let left, let elapsed else { return }
        waiting?.cancel()
        waiting = nil
        self.elapsed = nil
        self.left = max(.zero, left - elapsed())
    }
}
