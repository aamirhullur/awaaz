import AppKit
import QuartzCore

// ADR 0011 D377
final class MeetingWindow: NSPanel {
    var closes: () -> Void = {}
    var rest = NSRect.zero {
        didSet {
            guard rest != oldValue, !isMoving else { return }
            setFrame(rest, display: true)
        }
    }

    private let interactive: Bool
    private var isMoving = false

    init(interactive: Bool) {
        self.interactive = interactive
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
        ignoresMouseEvents = !interactive
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { interactive }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        closes()
    }

    override func resignKey() {
        super.resignKey()
        closes()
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
        orderOut(nil)
    }

    private func settled() {
        isMoving = false
        if frame != rest { setFrame(rest, display: true) }
    }
}
