import AppKit
import QuartzCore
import Synchronization

// ADR 0011 D377
final class MeetingWindow: NSPanel {
    enum Reach {
        case none
        // ADR 0011 D385
        case clicks
        case keys
    }

    var closes: () -> Void = {}
    var pointer: (Bool) -> Void = { _ in }
    var rest = NSRect.zero {
        didSet {
            guard rest != oldValue else { return }
            switch motion.phase {
            case .still: setFrame(rest, display: true)
            // ADR 0011 D385
            case .dropping:
                if let move = motion.turn(at: CACurrentMediaTime()) { settle(move) }
            case .lifting: break
            }
        }
    }

    private let reach: Reach
    private(set) var motion = WindowMotion() {
        didSet { lifting.set(motion.phase == .lifting) }
    }
    private nonisolated let lifting = Lifting()
    private var tracking: NSTrackingArea?

    init(reach: Reach) {
        self.reach = reach
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        // ADR 0011 D423
        allowsToolTipsWhenApplicationIsInactive = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .popUpMenu
        ignoresMouseEvents = reach == .none
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { reach == .keys }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        closes()
    }

    override func resignKey() {
        super.resignKey()
        closes()
    }

    // ADR 0011 D377
    override func isAccessibilityElement() -> Bool {
        motion.phase != .lifting && super.isAccessibilityElement()
    }

    override func accessibilityChildren() -> [Any]? {
        motion.phase == .lifting ? [] : super.accessibilityChildren()
    }

    // ADR 0011 D377
    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        lifting.isSet ? nil : super.accessibilityHitTest(point)
    }

    // ADR 0011 D385
    func trackPointer() {
        guard let contentView, tracking == nil else { return }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self)
        contentView.addTrackingArea(area)
        tracking = area
        pointer(hasPointer)
    }

    override func mouseEntered(with event: NSEvent) {
        guard event.trackingArea === tracking else { return super.mouseEntered(with: event) }
        pointer(true)
    }

    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea === tracking else { return super.mouseExited(with: event) }
        pointer(false)
    }

    func drop() {
        alphaValue = 0
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        setFrame(reduced ? rest : rest.offsetBy(dx: 0, dy: Brand.Meeting.dropRise), display: true)
        invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduced ? Brand.Meeting.reducedSeconds : Brand.Meeting.fadeInSeconds
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
        guard !reduced else { return motion.stand() }
        settle(motion.drop(at: CACurrentMediaTime(), for: Brand.Meeting.dropSeconds))
    }

    private func settle(_ move: WindowMotion.Move) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = move.seconds
            context.timingFunction = Brand.Meeting.timing(move.curve)
            animator().setFrame(rest, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.motion.lands(move) else { return }
                if self.frame != self.rest { self.setFrame(self.rest, display: true) }
            }
        }
    }

    func lift(then done: @escaping @MainActor () -> Void) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        closes = {}
        pointer = { _ in }
        motion.lift()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduced ? Brand.Meeting.reducedSeconds : Brand.Meeting.fadeOutSeconds
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 0
            if !reduced {
                animator().setFrame(
                    frame.offsetBy(dx: 0, dy: Brand.Meeting.liftRise), display: true)
            }
        } completionHandler: { [weak self] in
            Task { @MainActor in
                self?.orderOut(nil)
                done()
            }
        }
    }

    func vanish() {
        closes = {}
        pointer = { _ in }
        orderOut(nil)
    }
}

// ADR 0011 D377
private nonisolated final class Lifting: Sendable {
    private let value = Atomic<Bool>(false)

    var isSet: Bool { value.load(ordering: .acquiring) }

    func set(_ lifting: Bool) {
        value.store(lifting, ordering: .releasing)
    }
}
