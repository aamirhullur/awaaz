import AppKit
import QuartzCore
import SwiftUI
import os

// ADR 0011 D255
final class PreviewPanel: NSPanel, NSWindowDelegate {
    static let inset: CGFloat = Brand.Panel.shadowRadius * 2 + Brand.Panel.shadowOffset
    static let maxCardHeight: CGFloat =
        Brand.Panel.textTop + PreviewTextBlock.maxHeight + Brand.Panel.captionRowHeight

    private let model: PreviewModel
    private let placement = PreviewPlacement()
    private var screenInUse: NSScreen?
    private var isRepositioning = false
    private var lastShown = false
    // ADR 0011 D256
    private var drag: Drag?
    private var dispatch: Dispatch?
    private var asideMonitors: [Any] = []
    private var cardTracking: NSTrackingArea?
    // ADR 0013 D75
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    var fixedFrame: CGRect?

    private struct Drag {
        let pointer: CGPoint
        let origin: CGPoint
    }

    private struct Dispatch {
        let link: CADisplayLink
        let origin: CGPoint
        let travel: CGVector
        let startedAt: CFTimeInterval
    }

    // ADR 0011 D257
    static let capturableForRecording = AppFlavor.current == .dev

    // ADR 0013 D76
    static let identifier = NSUserInterfaceItemIdentifier("pill")

    private let launchCapturable: Bool

    // ADR 0011 D258
    func allowCapture(_ on: Bool) {
        sharingType = on || launchCapturable || Self.capturableForRecording ? .readOnly : .none
    }

    // ADR 0011 D259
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
        // ADR 0011 D260
        isMovableByWindowBackground = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        identifier = Self.identifier
        // ADR 0011 D261
        sharingType = capturable || Self.capturableForRecording ? .readOnly : .none
        // ADR 0011 D262
        let container = NSView(frame: CGRect(origin: .zero, size: initial))
        let host = NSHostingView(rootView: PreviewRoot(model: model))
        host.sizingOptions = []
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
        delegate = self
        observe()
    }

    // ADR 0011 D263
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where dispatch == nil:
            if let contentView {
                // ADR 0011 D264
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

    var cardCenter: CGPoint {
        let height =
            model.contentSize.height > 0 ? model.contentSize.height : Brand.Panel.pillHeight
        return CGPoint(x: frame.midX, y: frame.minY + Self.inset + height / 2)
    }

    // ADR 0011 D356
    private func trackCard() {
        guard let contentView else { return }
        let size = model.contentSize
        let card = CGRect(
            x: contentView.bounds.midX - size.width / 2, y: Self.inset, width: size.width,
            height: size.height)
        if cardTracking?.rect != card {
            if let cardTracking { contentView.removeTrackingArea(cardTracking) }
            let area = NSTrackingArea(
                rect: card, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
            contentView.addTrackingArea(area)
            cardTracking = area
        }
        let onScreen = card.offsetBy(dx: frame.minX, dy: frame.minY)
        model.isPointerOnCard = isVisible && onScreen.contains(pointer())
    }

    override func mouseEntered(with event: NSEvent) {
        guard event.trackingArea === cardTracking else { return super.mouseEntered(with: event) }
        model.isPointerOnCard = true
    }

    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea === cardTracking else { return super.mouseExited(with: event) }
        model.isPointerOnCard = false
    }

    func place() {
        placeHome()
    }

    // ADR 0011 D265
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

    // ADR 0011 D266
    func windowDidMove(_ notification: Notification) {
        guard !isRepositioning, dispatch == nil, drag != nil,
            let screen = screen ?? screenInUse
        else { return }
        placement.remember(cardFrame: frame.insetBy(dx: Self.inset, dy: Self.inset), on: screen)
    }

    // ADR 0011 D267
    private func observe() {
        withObservationTracking {
            _ = model.isShown
            _ = model.phase
            _ = model.contentSize
            if model.phase.isCarrying {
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
        guard model.isShown != lastShown else {
            if model.isShown { trackCard() }
            return
        }
        lastShown = model.isShown
        if model.isShown {
            present()
        } else {
            dismiss()
        }
    }

    private func present() {
        // ADR 0011 D268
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
        trackCard()
        withAnimation(Self.animation(Brand.Motion.panelShow, Brand.Motion.Reduced.panelShow)) {
            model.isPresented = true
        }
    }

    private func dismiss() {
        model.isPointerOnCard = false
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
            // ADR 0011 D269
            guard let self, !model.isShown else { return }
            orderOut(nil)
        }
    }

    // ADR 0011 D270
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

    func updateAside() {
        guard model.phase.isCarrying, isVisible, dispatch == nil else { return }
        let size = model.contentSize
        let card = CGRect(
            x: frame.midX - size.width / 2, y: frame.minY + Self.inset, width: size.width,
            height: size.height)
        // ADR 0011 D271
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

    private static func windowSize(cardWidth: CGFloat) -> CGSize {
        CGSize(width: cardWidth + 2 * inset, height: maxCardHeight + 2 * inset)
    }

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
