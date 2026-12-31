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
            let key =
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

    public typealias Attempt =
        @MainActor (CGPoint, _ isCurrent: @escaping @MainActor () -> Bool) async -> Bool

    // ADR 0005 D68
    @MainActor
    private final class Carry {
        let attempt: Attempt
        let missed: @MainActor () -> Void
        let ended: @MainActor (Ending) -> Void
        // ADR 0005 D66
        let retries: [Duration]
        // ADR 0005 D67
        var clicks = 0
        var pending: CGPoint?
        var isPaused = false
        var checking: Task<Void, Never>?
        var deadline: Task<Void, Never>?

        init(
            attempt: @escaping Attempt, missed: @escaping @MainActor () -> Void,
            ended: @escaping @MainActor (Ending) -> Void, retries: [Duration]
        ) {
            self.attempt = attempt
            self.missed = missed
            self.ended = ended
            self.retries = retries
        }
    }

    private let events: any CarryEvents
    private let duration: Duration
    private var carry: Carry?

    /// Whether a take is carried now.
    public var isCarrying: Bool { carry != nil }

    /// The check of the clicks heard so far, while one runs; it ends once they dropped, missed or went stale.
    public var currentCheck: Task<Void, Never>? { carry?.checking }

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
        attempt: @escaping Attempt,
        missed: @escaping @MainActor () -> Void = {},
        ended: @escaping @MainActor (Ending) -> Void
    ) {
        cancel()
        let carry = Carry(
            attempt: attempt, missed: missed, ended: ended, retries: Self.retries(settle: settle))
        self.carry = carry
        events.start(
            onClick: { [weak self] point in
                guard let self, self.carry === carry else { return }
                carry.pending = point
                carry.clicks += 1
                if carry.checking == nil {
                    carry.checking = Task { await self.check(carry) }
                }
            },
            onEscape: { [weak self] in self?.end(carry, .escape) },
            onPaste: { [weak self] in self?.end(carry, .pastedByHand) })
        startDeadline(carry)
    }

    private func check(_ carry: Carry) async {
        defer { carry.checking = nil }
        clicks: while self.carry === carry, let point = carry.pending {
            carry.pending = nil
            let click = carry.clicks
            let isCurrent: @MainActor () -> Bool = { [weak self] in
                self?.carry === carry && carry.clicks == click
            }
            for wait in carry.retries {
                try? await Task.sleep(for: wait)
                guard self.carry === carry else { return }
                if carry.pending != nil { continue clicks }
                let landed = await carry.attempt(point, isCurrent)
                guard self.carry === carry else { return }
                if landed { return cancel() }
                if carry.pending != nil { continue clicks }
            }
            if !carry.isPaused { startDeadline(carry) }
            carry.missed()
        }
    }

    /// Ends the carry as Escape does: the card's Done.
    public func finish() {
        if let carry { end(carry, .escape) }
    }

    /// Stops the clock while a new take is said, so the carry outlasts it; clicks still drop.
    public func pause() {
        carry?.isPaused = true
        carry?.deadline?.cancel()
    }

    /// Starts the clock again, from the full duration, after a pause; true when it did.
    @discardableResult
    public func resume() -> Bool {
        guard let carry, carry.isPaused else { return false }
        carry.isPaused = false
        startDeadline(carry)
        return true
    }

    private func startDeadline(_ carry: Carry) {
        carry.deadline?.cancel()
        carry.deadline = Task { [weak self, duration] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.end(carry, .timedOut)
        }
    }

    /// Ends the carry quietly; the text stays on the clipboard.
    public func cancel() {
        events.stop()
        carry?.deadline?.cancel()
        carry = nil
    }

    private func end(_ carry: Carry, _ ending: Ending) {
        guard self.carry === carry else { return }
        cancel()
        carry.ended(ending)
    }
}
