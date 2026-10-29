import AppKit

/// Hears the clicks and the Escape that end a carried take, in any app. A global monitor only
/// listens: the click still reaches the app, and Escape still does what it does there. A click
/// is reported with where it was let go, in Quartz coordinates; a drag is no click.
@MainActor
public protocol CarryEvents: AnyObject {
    func start(
        onClick: @escaping @MainActor (CGPoint) -> Void,
        onEscape: @escaping @MainActor () -> Void)
    func stop()
}

/// `CarryEvents` over NSEvent's global monitor, which needs the Accessibility grant awaaz has.
@MainActor
public final class GlobalCarryEvents: CarryEvents {
    private var monitor: Any?
    /// Where the mouse went down, so a mouse-up far from it reads as a drag.
    private var down: CGPoint?

    public init() {}

    public func start(
        onClick: @escaping @MainActor (CGPoint) -> Void,
        onEscape: @escaping @MainActor () -> Void
    ) {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .keyDown]
        ) { [weak self] event in
            let type = event.type
            let point = event.cgEvent?.location
            let isEscape = type == .keyDown && event.keyCode == Self.escapeKeyCode
            MainActor.assumeIsolated {
                guard let self else { return }
                switch type {
                case .leftMouseDown:
                    self.down = point
                case .leftMouseUp:
                    defer { self.down = nil }
                    guard let point, let down = self.down,
                        hypot(point.x - down.x, point.y - down.y) <= Self.dragDistance
                    else { return }
                    onClick(point)
                default:
                    if isEscape { onEscape() }
                }
            }
        }
    }

    /// How far the pointer may move between down and up for it to be a click, in points.
    static let dragDistance: CGFloat = 4

    public func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static let escapeKeyCode: UInt16 = 53
}

/// A take carried on the clipboard until the next click puts the focus in a text field: the
/// click's field gets the paste. Escape, `duration` running out, or `cancel` (a new take) ends
/// it with the text still on the clipboard. One take is carried at a time; a new carry ends
/// the last.
@MainActor
public final class Carrier {
    /// How a carry ended without a drop.
    public enum Ending: Equatable, Sendable {
        case escape
        case timedOut
    }

    private let events: any CarryEvents
    private let duration: Duration
    private var deadline: Task<Void, Never>?
    private var isPaused = false
    private var attempt: (@MainActor (CGPoint) async -> Bool)?
    private var ended: (@MainActor (Ending) -> Void)?
    /// Counts carries, so a click's late attempt never lands a take carried after it.
    private var generation = 0

    /// Whether a take is carried now.
    public var isCarrying: Bool { attempt != nil }

    public init(events: any CarryEvents, duration: Duration) {
        self.events = events
        self.duration = duration
    }

    /// Carries a take: after each click, once `settle` has passed, `attempt` tries the paste
    /// at the click's point and returns whether it landed, which ends the carry. `ended` hears
    /// an Escape or the time running out.
    public func start(
        settle: Duration, attempt: @escaping @MainActor (CGPoint) async -> Bool,
        ended: @escaping @MainActor (Ending) -> Void
    ) {
        cancel()
        generation += 1
        let current = generation
        self.attempt = attempt
        self.ended = ended
        events.start(
            onClick: { [weak self] point in
                Task { @MainActor in
                    try? await Task.sleep(for: settle)
                    guard let self, self.generation == current, let attempt = self.attempt
                    else { return }
                    if await attempt(point), self.generation == current {
                        self.cancel()
                    }
                }
            },
            onEscape: { [weak self] in
                guard let self, self.generation == current else { return }
                self.end(.escape)
            })
        startDeadline()
    }

    /// Stops the clock while a new take is said, so the carry outlasts it; clicks still drop.
    public func pause() {
        guard isCarrying else { return }
        isPaused = true
        deadline?.cancel()
        deadline = nil
    }

    /// Starts the clock again, from the full duration, after a pause; true when it did.
    @discardableResult
    public func resume() -> Bool {
        guard isCarrying, isPaused else { return false }
        isPaused = false
        startDeadline()
        return true
    }

    private func startDeadline() {
        let current = generation
        deadline?.cancel()
        deadline = Task { [weak self, duration] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, self.generation == current else { return }
            self.end(.timedOut)
        }
    }

    /// Ends the carry quietly; the text stays on the clipboard.
    public func cancel() {
        generation += 1
        isPaused = false
        events.stop()
        deadline?.cancel()
        deadline = nil
        attempt = nil
        ended = nil
    }

    private func end(_ ending: Ending) {
        let ended = ended
        cancel()
        ended?(ending)
    }
}
