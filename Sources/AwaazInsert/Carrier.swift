import AppKit

/// Hears the clicks, the Escape and the Command V that end a carried take, in any app. A global
/// monitor only listens: the click still reaches the app, and the keys still do what they do
/// there. A click is reported with where it was let go, in Quartz coordinates; a drag is no
/// click.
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
    /// Where the mouse went down, so a mouse-up far from it reads as a drag.
    private var down: CGPoint?

    public init() {}

    public func start(
        onClick: @escaping @MainActor (CGPoint) -> Void,
        onEscape: @escaping @MainActor () -> Void,
        onPaste: @escaping @MainActor () -> Void
    ) {
        stop()
        // Looked up once per carry, as the paster does for its own Cmd-V: on Dvorak, Paste is
        // Command with the key that types V, not the ANSI V (2026-11-12).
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

    /// How far the pointer may move between down and up for it to be a click, in points.
    static let dragDistance: CGFloat = 4

    public func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// The keys a carry listens for.
    enum Key: Equatable {
        case escape
        case paste
    }

    /// Escape, or Command with `pasteCode` and no other modifier; nil for every other key.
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

    /// The key that pastes with Command in `layout`, found as the paster finds the key it posts.
    nonisolated static func pasteKeyCode(in layout: KeyLayout?) -> UInt16 {
        UInt16(SystemKeyEvents.keyCode(for: .commandV, in: layout))
    }

    nonisolated static let escapeKeyCode: UInt16 = 53
}

/// A take carried on the clipboard until the next click puts the focus in a text field: the
/// click's field gets the paste. Escape, a paste by hand, `duration` running out, `finish` (the
/// card's Done) or `cancel` (a new take) ends it with the text still on the clipboard. One take
/// is carried at a time; a new carry ends the last.
///
/// Clicks are checked one at a time, the latest kept: a click made while the last is still
/// being checked replaces it rather than being thrown away. Each click is looked at again over
/// `retries` after it, since an app can move the focus well after the click that asked for it
/// (Electron, a web view, an app the click brought forward). A click that never lands is a miss:
/// the clock starts again and `missed` hears it.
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
    /// The waits before each look at a click, from the click and then from the last look.
    private var retries: [Duration] = []
    /// The click waiting to be checked, the latest.
    private var pending: CGPoint?
    /// Counts clicks, so a check can tell whether a newer click came while it waited.
    private var clicks = 0
    /// The loop checking clicks, while one runs.
    private var checking: Task<Void, Never>?
    /// Counts carries, so a click's late attempt never lands a take carried after it.
    private var generation = 0

    /// Whether a take is carried now.
    public var isCarrying: Bool { attempt != nil }

    public init(events: any CarryEvents, duration: Duration) {
        self.events = events
        self.duration = duration
    }

    /// The waits before each look at a click: `settle`, then again, then twice and four times
    /// it, which at the app's 80 ms covers about 0.6 s after the click.
    public static func retries(settle: Duration) -> [Duration] {
        [settle, settle, settle * 2, settle * 4]
    }

    /// Carries a take: after each click, over `retries(settle:)`, `attempt` tries the paste at
    /// the click's point and returns whether it landed, which ends the carry. `attempt` must
    /// ask its `isCurrent` after its last wait and paste only when it is still true: a newer
    /// click, or a carry that replaced this one, makes it false, and nothing awaited may run
    /// between that answer and the paste. `missed` hears a click that never landed; `ended`
    /// hears the carry end without a drop.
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

    /// Checks the pending clicks of carry `current` until none is left or one lands.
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
