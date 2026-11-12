import AppKit
import QuartzCore
import SwiftUI
import os

/// The floating, non-activating window that hosts `PreviewView` above every space. It is sized
/// once for the largest card, so SwiftUI grows the pill into the card inside it without the
/// window resizing; it appears after the armed delay, and it leaves either along the path it came
/// or, after an insert, by travelling to the insertion point while the card shrinks and fades.
final class PreviewPanel: NSPanel, NSWindowDelegate {
    /// Transparent margin around the card that the shadow draws into.
    static let inset: CGFloat = Brand.Panel.shadowRadius * 2 + Brand.Panel.shadowOffset
    /// The tallest the card gets: the space above the text, five lines, the caption row.
    static let maxCardHeight: CGFloat =
        Brand.Panel.textTop + PreviewTextBlock.maxHeight + Brand.Panel.captionRowHeight

    private let model: PreviewModel
    private let placement = PreviewPlacement()
    private var screenInUse: NSScreen?
    private var isRepositioning = false
    private var lastShown = false
    /// The drag in progress: where the pointer and the window were when the button went down.
    /// Every move while it is set is the person's and is remembered; any other move of the
    /// window is not.
    private var drag: Drag?
    private var dispatch: Dispatch?
    /// The pointer monitors while a take is carried, so the card stands aside under it.
    private var asideMonitors: [Any] = []
    /// Where the pointer is on screen. A test sets it, with `fixedFrame`, to drive the panel off
    /// every screen, so a run never shows on or reads the person's.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// Where the window sits whenever it comes home, instead of the active screen; set by tests.
    var fixedFrame: CGRect?

    /// One drag of the card, from the button going down to it coming up.
    private struct Drag {
        let pointer: CGPoint
        let origin: CGPoint
    }

    /// One dispatch in flight: the display link that drives it and where the window started.
    private struct Dispatch {
        let link: CADisplayLink
        let origin: CGPoint
        let travel: CGVector
        let startedAt: CFTimeInterval
    }

    /// Whether every panel is capturable, as the launch demo's is: in Awaaz Dev, so the pill can be
    /// screenshotted the pill and its notices while they are designed; never in Awaaz, since the
    /// notice of a learned word can name a client. The Privacy page's Screen row reads it too.
    static let capturableForRecording = AppFlavor.current == .dev

    /// The panel's window identifier, which Accessibility reports, so the E2E harness finds the
    /// pill while the app stays in the background.
    static let identifier = NSUserInterfaceItemIdentifier("pill")

    /// Whether the panel was made capturable for the launch demo.
    private let launchCapturable: Bool

    /// Lets screenshots and recordings see the panel while `on`, for a bug the person wants to
    /// capture; off, it goes back to what it was made with.
    func allowCapture(_ on: Bool) {
        sharingType = on || launchCapturable || Self.capturableForRecording ? .readOnly : .none
    }

    /// `capturable` lets screenshots and recordings see the panel, for the design checks the
    /// launch demo exists for; in the product the live transcript and the notices stay out of
    /// them, unless `capturableForRecording` is on.
    init(model: PreviewModel, capturable: Bool = false) {
        self.model = model
        launchCapturable = capturable
        let initial = Self.windowSize(cardWidth: Brand.Panel.cardWidth)
        super.init(
            contentRect: CGRect(origin: .zero, size: initial),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        // The panel moves itself (`sendEvent`): a window server drag tiles the window to half
        // the screen when Option is held, and Option is Awaaz Dev's dictation key.
        isMovableByWindowBackground = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        identifier = Self.identifier
        // The live transcript stays out of screenshots, screen recordings and screen sharing,
        // except when the launch demo shows the panel for a screenshot or the temporary
        // recording flag is on.
        sharingType = capturable || Self.capturableForRecording ? .readOnly : .none
        // A plain container between the window and the hosting view: as the content view itself,
        // the hosting view would resize the window to its ideal size from the top-left corner.
        let container = NSView(frame: CGRect(origin: .zero, size: initial))
        let host = NSHostingView(rootView: PreviewRoot(model: model))
        host.sizingOptions = []
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
        delegate = self
        model.isPointerOnCard = { [weak self] in self?.isPointerOnCard ?? false }
        observe()
    }

    /// Any click on the card drags it, in every state, except one on the notice's button, which
    /// runs at once: the panel never becomes key, so the click is taken here, the first one, and
    /// the app the person is typing in keeps focus. Moving by the window background alone left
    /// the drag to the window server's idea of the SwiftUI content, which missed most clicks on
    /// the pill. The panel follows the pointer itself rather than through `performDrag`: the
    /// window server's drag tiles a window held with Option to half the screen, showing a grey
    /// half-screen preview and then snapping the card there (2026-10-05).
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where dispatch == nil:
            if let contentView {
                // SwiftUI reports the button's frame from the top left of the content.
                let point = event.locationInWindow
                let flipped = CGPoint(x: point.x, y: contentView.bounds.height - point.y)
                if model.tapNotice(at: flipped) || model.tapCarryDone(at: flipped) { return }
            }
            drag = Drag(pointer: NSEvent.mouseLocation, origin: frame.origin)
        case .leftMouseDragged:
            guard let drag, dispatch == nil else {
                super.sendEvent(event)
                return
            }
            let pointer = NSEvent.mouseLocation
            let moved = CGRect(
                origin: CGPoint(
                    x: drag.origin.x + pointer.x - drag.pointer.x,
                    y: drag.origin.y + pointer.y - drag.pointer.y),
                size: frame.size)
            setFrameOrigin(constrainFrameRect(moved, to: screen ?? screenInUse).origin)
        case .leftMouseUp where drag != nil:
            drag = nil
        default:
            super.sendEvent(event)
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Where the card's centre is on screen now, for a dispatch target relative to the panel.
    var cardCenter: CGPoint {
        let height =
            model.contentSize.height > 0 ? model.contentSize.height : Brand.Panel.pillHeight
        return CGPoint(x: frame.midX, y: frame.minY + Self.inset + height / 2)
    }

    /// Whether the pointer is on the card as SwiftUI laid it out, centred at the bottom of the
    /// window above the shadow margin.
    private var isPointerOnCard: Bool {
        guard isVisible else { return false }
        let size = model.contentSize
        let card = CGRect(
            x: frame.midX - size.width / 2, y: frame.minY + Self.inset, width: size.width,
            height: size.height)
        return card.contains(pointer())
    }

    /// Moves the card back to its remembered place, or home after a reset.
    func place() {
        placeHome()
    }

    /// Keeps the card area inside the visible frame by the edge margin, during drags included.
    /// A dispatch may travel anywhere, even off the edge, so it is left alone.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        guard dispatch == nil, let screen else { return frameRect }
        let bounds = screen.visibleFrame
            .insetBy(dx: Brand.Panel.edgeMargin, dy: Brand.Panel.edgeMargin)
            .insetBy(dx: -Self.inset, dy: -Self.inset)
        var frame = frameRect
        frame.origin.x = min(
            max(frame.minX, bounds.minX), max(bounds.minX, bounds.maxX - frame.width))
        frame.origin.y = min(
            max(frame.minY, bounds.minY), max(bounds.minY, bounds.maxY - frame.height))
        return frame
    }

    /// Remembers where a drag left the card. Only a drag counts: AppKit also posts moves when it
    /// orders the window in, and a dispatch moves it on purpose.
    func windowDidMove(_ notification: Notification) {
        guard !isRepositioning, dispatch == nil, drag != nil,
            let screen = screen ?? screenInUse
        else { return }
        placement.remember(cardFrame: frame.insetBy(dx: Self.inset, dy: Self.inset), on: screen)
    }

    /// Re-arms observation of the model's visibility after every change. It re-arms before
    /// syncing so a change made while syncing is not missed.
    private func observe() {
        withObservationTracking {
            _ = model.isShown
            _ = model.phase
            if model.phase.isCarrying {
                _ = model.contentSize
                _ = model.carryDoneFrame
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                observe()
                sync()
            }
        }
    }

    private func sync() {
        defer { followPointerWhileCarrying(model.isShown && model.phase.isCarrying) }
        guard model.isShown != lastShown else { return }
        lastShown = model.isShown
        if model.isShown {
            present()
        } else {
            dismiss()
        }
    }

    private func present() {
        // A take that starts while the panel is leaving takes it over: a dispatch is abandoned
        // and the card comes back from nothing at home; a hide is retargeted by the show spring.
        if dispatch != nil {
            endDispatch()
            model.isPresented = false
        }
        screenInUse = Self.activeScreen()
        drag = nil
        if let screen = screenInUse {
            model.cardWidth = min(
                Brand.Panel.cardWidth, screen.visibleFrame.width - Brand.Panel.screenMargin)
        }
        placeHome()
        if !isVisible {
            orderFrontRegardless()
            contentView?.layoutSubtreeIfNeeded()
        }
        withAnimation(Self.animation(Brand.Motion.panelShow, Brand.Motion.Reduced.panelShow)) {
            model.isPresented = true
        }
    }

    private func dismiss() {
        if model.leavesByDispatch, let target = model.dispatchTarget, !Self.reduceMotion {
            startDispatch(to: target)
            return
        }
        let animation =
            model.leavesByDispatch
            ? Brand.Motion.Reduced.dispatch
            : Self.animation(Brand.Motion.panelHide, Brand.Motion.Reduced.panelHide)
        model.dispatchFinished()
        withAnimation(animation, completionCriteria: .removed) {
            model.isPresented = false
        } completion: { [weak self] in
            // A take that started during the hide keeps the panel; the show retargeted it.
            guard let self, !model.isShown else { return }
            orderOut(nil)
        }
    }

    // MARK: Standing aside

    /// While a take is carried the card sits where chat boxes do, at the bottom centre, and a
    /// click on it only dragged it: the box under it could not be clicked (2026-11-11). So
    /// while a take is carried, the pointer on the card, off Done, fades the card and lets
    /// clicks through to the box under it. The pointer is followed by its move events, from
    /// other apps and from this one, only while a take is carried.
    /// It is worked out again on every sync while on, after the card is presented and as the
    /// card or Done move, so a pointer that does not move still gets the right answer.
    private func followPointerWhileCarrying(_ on: Bool) {
        guard on != !asideMonitors.isEmpty else {
            if on { updateAside() }
            return
        }
        if on {
            acceptsMouseMovedEvents = true
            let moved: NSEvent.EventTypeMask = [.mouseMoved]
            if let global = NSEvent.addGlobalMonitorForEvents(
                matching: moved,
                handler: { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateAside() }
                })
            {
                asideMonitors.append(global)
            }
            if let local = NSEvent.addLocalMonitorForEvents(
                matching: moved,
                handler: { [weak self] event in
                    self?.updateAside()
                    return event
                })
            {
                asideMonitors.append(local)
            }
            updateAside()
        } else {
            asideMonitors.forEach(NSEvent.removeMonitor)
            asideMonitors = []
            acceptsMouseMovedEvents = false
            ignoresMouseEvents = false
            model.standsAside = false
        }
    }

    /// Works out again whether the card stands aside, from where the pointer is now: what each
    /// move of the pointer does while a take is carried.
    func updateAside() {
        guard model.phase.isCarrying, isVisible, dispatch == nil else { return }
        let size = model.contentSize
        let card = CGRect(
            x: frame.midX - size.width / 2, y: frame.minY + Self.inset, width: size.width,
            height: size.height)
        // Done's frame is reported from the top left of the content; the window is borderless,
        // so the content is the whole window.
        let reported = model.carryDoneFrame
        let done =
            reported.isNull
            ? CGRect.null
            : CGRect(
                x: frame.minX + reported.minX, y: frame.maxY - reported.maxY,
                width: reported.width, height: reported.height
            ).insetBy(dx: -Brand.Panel.carryDoneSlop, dy: -Brand.Panel.carryDoneSlop)
        let aside = PreviewModel.standsAside(
            pointer: pointer(), card: card, done: done)
        if ignoresMouseEvents != aside { ignoresMouseEvents = aside }
        if model.standsAside != aside { model.standsAside = aside }
    }

    // MARK: Dispatch

    /// Sends the card to `target`: the window travels so the card's centre reaches it while the
    /// card shrinks to 0.12 on the dispatch spring and fades out evenly over the dispatch time,
    /// both driven by the display.
    private func startDispatch(to target: CGPoint) {
        let center = cardCenter
        guard let contentView else { return }
        let link = contentView.displayLink(target: self, selector: #selector(dispatchStep(_:)))
        dispatch = Dispatch(
            link: link, origin: frame.origin,
            travel: CGVector(dx: target.x - center.x, dy: target.y - center.y),
            startedAt: CACurrentMediaTime())
        link.add(to: .main, forMode: .common)
        Logger.app.debug(
            "dispatch toward \(target.x, format: .fixed(precision: 0)), \(target.y, format: .fixed(precision: 0))"
        )
    }

    @objc private func dispatchStep(_ link: CADisplayLink) {
        guard let dispatch else { return }
        let elapsed = link.targetTimestamp - dispatch.startedAt
        let progress = min(1, max(0, Brand.Motion.dispatch.value(target: 1.0, time: elapsed)))
        isRepositioning = true
        setFrameOrigin(
            CGPoint(
                x: dispatch.origin.x + dispatch.travel.dx * progress,
                y: dispatch.origin.y + dispatch.travel.dy * progress))
        isRepositioning = false
        model.dispatchProgress = progress
        model.dispatchOpacity = max(0, 1 - elapsed / Brand.Timing.dispatch.seconds)
        guard elapsed >= Brand.Timing.dispatch.seconds else { return }
        orderOut(nil)
        model.isPresented = false
        endDispatch()
        placeHome()
    }

    private func endDispatch() {
        dispatch?.link.invalidate()
        dispatch = nil
        model.dispatchFinished()
    }

    // MARK: Placement

    /// Puts the window where the card lives on the active screen: bottom centre plus the
    /// remembered drag offset, the card's largest size kept inside the visible frame.
    private func placeHome() {
        if let fixedFrame {
            if fixedFrame != frame { setFrame(fixedFrame, display: true) }
            return
        }
        guard let screen = screenInUse ?? Self.activeScreen() else { return }
        let size = Self.windowSize(cardWidth: model.cardWidth)
        let card = CGSize(width: model.cardWidth, height: Self.maxCardHeight)
        let origin = placement.origin(for: card, on: screen)
        let target = CGRect(
            x: origin.x - Self.inset, y: origin.y - Self.inset, width: size.width,
            height: size.height)
        guard target != frame else { return }
        isRepositioning = true
        setFrame(target, display: true)
        isRepositioning = false
    }

    /// The window for a card of `cardWidth` at its tallest, plus the shadow margin all round.
    private static func windowSize(cardWidth: CGFloat) -> CGSize {
        CGSize(width: cardWidth + 2 * inset, height: maxCardHeight + 2 * inset)
    }

    /// The screen under the pointer, where the person is working; the main screen otherwise.
    private static func activeScreen() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }

    private static func animation(_ standard: Animation, _ reduced: Animation) -> Animation {
        Brand.Motion.animation(standard, reduced, reduceMotion: reduceMotion)
    }

    private static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
