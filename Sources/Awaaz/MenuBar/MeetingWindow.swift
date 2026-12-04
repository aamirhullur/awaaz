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
            guard rest != oldValue, !isMoving else { return }
            setFrame(rest, display: true)
        }
    }

    private let reach: Reach
    private var isMoving = false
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
        isMoving = !reduced
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduced ? Brand.Meeting.reducedSeconds : Brand.Meeting.fadeInSeconds
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
        guard !reduced else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Brand.Meeting.dropSeconds
            context.timingFunction = Brand.Meeting.settle
            animator().setFrame(rest, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in self?.settled() }
        }
    }

    func lift(then done: @escaping @MainActor () -> Void) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        closes = {}
        pointer = { _ in }
        isMoving = true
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
        isMoving = false
        if frame != rest { setFrame(rest, display: true) }
    }
}
