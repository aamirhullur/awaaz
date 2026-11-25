import AppKit

// ADR 0005 D218
/// Hears the clicks, the Escape and the Command V that end a carried take, in any app.
@MainActor
public protocol CarryEvents: AnyObject {
    func start(
        onClick: @escaping @MainActor (CGPoint) -> Void,
        onEscape: @escaping @MainActor () -> Void,
        onPaste: @escaping @MainActor () -> Void)
    func stop()
}

/// `CarryEvents` over NSEvent's global monitor, which needs the Accessibility grant awaaz has.
@MainActor
public final class GlobalCarryEvents: CarryEvents {
    private var monitor: Any?
    // ADR 0005 D62
    private var down: CGPoint?

    public init() {}

    public func start(
        onClick: @escaping @MainActor (CGPoint) -> Void,
        onEscape: @escaping @MainActor () -> Void,
        onPaste: @escaping @MainActor () -> Void
    ) {
        stop()
        // ADR 0005 D63
        let pasteCode = Self.pasteKeyCode(in: KeyLayout.current())
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .keyDown]
        ) { [weak self] event in
            let type = event.type
            let point = event.cgEvent?.location
            let key: Key? =
                type == .keyDown
                ? Self.key(code: event.keyCode, flags: event.modifierFlags, pasteCode: pasteCode)
                : nil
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
                    switch key {
                    case .escape: onEscape()
                    case .paste: onPaste()
                    case nil: break
                    }
                }
            }
        }
    }

    // ADR 0005 D64
    static let dragDistance: CGFloat = 4

    public func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    enum Key: Equatable {
        case escape
        case paste
    }

    nonisolated static func key(
        code: UInt16, flags: NSEvent.ModifierFlags, pasteCode: UInt16
    )
        -> Key?
    {
        let held = flags.intersection([.command, .option, .control, .shift])
        if code == escapeKeyCode { return .escape }
        if code == pasteCode, held == .command { return .paste }
        return nil
    }

    // ADR 0005 D65
    nonisolated static func pasteKeyCode(in layout: KeyLayout?) -> UInt16 {
        UInt16(SystemKeyEvents.keyCode(for: .commandV, in: layout))
    }

    nonisolated static let escapeKeyCode: UInt16 = 53
}

// ADR 0005 D217
/// A take carried on the clipboard until the next click puts the focus in a text field.
@MainActor
public final class Carrier {
    /// How a carry ended without a drop.
    public enum Ending: Equatable, Sendable {
        case escape
        /// The person pasted with Command V; the words went wherever they pasted.
        case pastedByHand
        case timedOut
    }

    private let events: any CarryEvents
    private let duration: Duration
    private var deadline: Task<Void, Never>?
    private var isPaused = false
    private var attempt:
        (@MainActor (CGPoint, _ isCurrent: @escaping @MainActor () -> Bool) async -> Bool)?
    private var ended: (@MainActor (Ending) -> Void)?
    private var missed: (@MainActor () -> Void)?
    // ADR 0005 D66
    private var retries: [Duration] = []
    private var pending: CGPoint?
    // ADR 0005 D67
    private var clicks = 0
    private var checking: Task<Void, Never>?
    // ADR 0005 D68
    private var generation = 0

    /// Whether a take is carried now.
    public var isCarrying: Bool { attempt != nil }

    /// The check of the clicks heard so far, while one runs; it ends once they dropped, missed or went stale.
    public var currentCheck: Task<Void, Never>? { checking }

    public init(events: any CarryEvents, duration: Duration) {
        self.events = events
        self.duration = duration
    }

    // ADR 0005 D216
    /// The waits before each look at a click: settle, then again, then twice and four times it.
    public static func retries(settle: Duration) -> [Duration] {
        [settle, settle, settle * 2, settle * 4]
    }

    // ADR 0005 D215
    /// Carries a take, trying the paste at each click's point until one lands.
    public func start(
        settle: Duration,
        attempt:
            @escaping @MainActor (CGPoint, _ isCurrent: @escaping @MainActor () -> Bool)
            async -> Bool,
        missed: @escaping @MainActor () -> Void = {},
        ended: @escaping @MainActor (Ending) -> Void
    ) {
        cancel()
        generation += 1
        let current = generation
        self.attempt = attempt
        self.ended = ended
        self.missed = missed
        retries = Self.retries(settle: settle)
        events.start(
            onClick: { [weak self] point in
                guard let self, self.generation == current else { return }
                self.pending = point
                self.clicks += 1
                if self.checking == nil {
                    self.checking = Task { await self.check(current) }
                }
            },
            onEscape: { [weak self] in
                guard let self, self.generation == current else { return }
                self.end(.escape)
            },
            onPaste: { [weak self] in
                guard let self, self.generation == current else { return }
                self.end(.pastedByHand)
            })
        startDeadline()
    }

    private func check(_ current: Int) async {
        defer { if generation == current { checking = nil } }
        while generation == current, let point = pending {
            pending = nil
            let click = clicks
            let isCurrent: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return self.generation == current && self.clicks == click
            }
            var superseded = false
            for wait in retries {
                try? await Task.sleep(for: wait)
                guard generation == current else { return }
                if pending != nil {
                    superseded = true
                    break
                }
                guard let attempt else { return }
                if await attempt(point, isCurrent) {
                    if generation == current { cancel() }
                    return
                }
                guard generation == current else { return }
                if pending != nil {
                    superseded = true
                    break
                }
            }
            if !superseded {
                if !isPaused { startDeadline() }
                missed?()
            }
        }
    }

    /// Ends the carry as Escape does: the card's Done.
    public func finish() {
        guard isCarrying else { return }
        end(.escape)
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
        missed = nil
        pending = nil
        checking = nil
    }

    private func end(_ ending: Ending) {
        let ended = ended
        cancel()
        ended?(ending)
    }
}
