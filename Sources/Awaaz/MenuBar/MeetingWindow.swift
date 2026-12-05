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
            switch motion {
            case .still: setFrame(rest, display: true)
            // ADR 0011 D385
            case .dropping: settle(to: rest, over: Brand.Meeting.dropSeconds)
            case .lifting: break
            }
        }
    }

    private let reach: Reach
    private var motion = Motion.still
    private var moves = 0
    private var tracking: NSTrackingArea?

    private enum Motion {
        case still
        case dropping
        case lifting
    }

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
        pointer(rest.contains(NSEvent.mouseLocation))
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
        motion = reduced ? .still : .dropping
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduced ? Brand.Meeting.reducedSeconds : Brand.Meeting.fadeInSeconds
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
        guard !reduced else { return }
        settle(to: rest, over: Brand.Meeting.dropSeconds)
    }

    private func settle(to rest: NSRect, over seconds: TimeInterval) {
        moves += 1
        let move = moves
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            context.timingFunction = Brand.Meeting.settle
            animator().setFrame(rest, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.moves == move else { return }
                self.settled()
            }
        }
    }

    func lift(then done: @escaping @MainActor () -> Void) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        closes = {}
        pointer = { _ in }
        motion = .lifting
        moves += 1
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

    private func settled() {
        motion = .still
        if frame != rest { setFrame(rest, display: true) }
    }
}
