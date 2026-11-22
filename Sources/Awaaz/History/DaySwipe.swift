import AppKit

// ADR 0011 D123
final class DaySwipe {
    var isActive = false
    private var monitor: Any?
    private var travel: CGFloat = 0
    private var hasMoved = false

    private static let threshold: CGFloat = 40

    // ADR 0011 D124
    func start(_ move: @escaping (Int) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handle(event, move: move) ?? event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    private func handle(_ event: NSEvent, move: (Int) -> Void) -> NSEvent? {
        guard isActive, event.hasPreciseScrollingDeltas else { return event }
        if event.phase == .began {
            travel = 0
            hasMoved = false
        }
        guard event.momentumPhase.isEmpty,
            abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        else { return event }
        travel += event.scrollingDeltaX
        if !hasMoved, let step = Self.step(forTravel: travel) {
            hasMoved = true
            move(step)
        }
        return nil
    }

    // ADR 0011 D125
    static func step(forTravel travel: CGFloat) -> Int? {
        guard abs(travel) > threshold else { return nil }
        return travel < 0 ? 1 : -1
    }
}
