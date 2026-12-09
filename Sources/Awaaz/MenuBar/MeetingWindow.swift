import AppKit
import QuartzCore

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
    private(set) var motion = WindowMotion()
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
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .popUpMenu
        ignoresMouseEvents = reach == .none
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { reach == .keys }
    override var canBecomeMain: Bool { false }

    // ADR 0011 D384
    static let keyGoes = Notification.Name("MeetingWindow.keyGoes")
    static let keyWent = Notification.Name("MeetingWindow.keyWent")

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { return super.sendEvent(event) }
        NotificationCenter.default.post(name: Self.keyGoes, object: self)
        super.sendEvent(event)
        NotificationCenter.default.post(name: Self.keyWent, object: self)
    }

    override func cancelOperation(_ sender: Any?) {
        closes()
    }

    override func resignKey() {
        super.resignKey()
        closes()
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
