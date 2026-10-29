import AppKit

/// Turns a two-finger horizontal swipe over the Takes header into a move of one day. A local
/// event monitor watches scroll events only while the pointer is over the header, and each
/// gesture moves at most one day.
final class DaySwipe {
    /// Whether the pointer is over the header; scrolls elsewhere are left alone.
    var isActive = false
    private var monitor: Any?
    private var travel: CGFloat = 0
    private var hasMoved = false

    /// Points of horizontal travel that count as a swipe.
    private static let threshold: CGFloat = 40

    /// Starts watching; `move` receives -1 for the previous day and 1 for the next.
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

    /// The day a swipe of `travel` points moves to, or nil while it is under the threshold.
    /// Fingers moving left (negative travel) reveal what lies to the right: the next day, 1.
    static func step(forTravel travel: CGFloat) -> Int? {
        guard abs(travel) > threshold else { return nil }
        return travel < 0 ? 1 : -1
    }
}
