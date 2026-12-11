import AppKit
import SwiftUI

// ADR 0011 D384
struct OverlayScroller: NSViewRepresentable {
    var marked: (Mark) -> Void = { _ in }
    let lander: Lander

    // ADR 0011 D384
    final class Lander {
        fileprivate weak var pin: Pin?

        func land(over seconds: TimeInterval) { pin?.land(over: seconds) }

        func hold() { pin?.hold() }
    }

    struct Mark {
        enum Kind: Equatable {
            case liveStarted
            case liveEnded
            case wheelBegan
            case wheel(LinesFollow.Toward)
            case scroller(LinesFollow.Toward)
        }

        let kind: Kind
        let offset: CGFloat
    }

    func makeNSView(context: Context) -> Pin {
        let pin = Pin()
        pin.marked = marked
        lander.pin = pin
        return pin
    }

    func updateNSView(_ view: Pin, context: Context) {
        view.marked = marked
        lander.pin = view
    }

    final class Pin: NSView {
        var marked: (Mark) -> Void = { _ in }
        private var watches: [NSKeyValueObservation] = []
        private var observers: [any NSObjectProtocol] = []
        private var wheels: Any?
        private weak var watched: NSScrollView?
        private var scrolling = false
        private var posting = false
        private var way: LinesFollow.Toward?
        private var leaning: LinesFollow.Toward?
        private var travel: CGFloat = 0
        private var landing: TimeInterval?
        private var target: NSPoint?
        private var flights = 0
        static let jitter: CGFloat = 2

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            watchScroll()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watchScroll()
        }

        private func watchScroll() {
            guard let scroll = enclosingScrollView else {
                stop()
                return
            }
            pin()
            guard scroll !== watched else { return }
            stop()
            watched = scroll
            watches = [
                watching(\.scrollerStyle, on: scroll), watching(\.verticalScroller, on: scroll),
            ]
            observers = [
                listen(NSScrollView.willStartLiveScrollNotification, on: scroll, as: .liveStarted),
                listen(NSScrollView.didEndLiveScrollNotification, on: scroll, as: .liveEnded),
                resized(scroll.documentView), resized(scroll.contentView),
            ].compactMap(\.self)
            wheels = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                if let self, self.covers(event) {
                    self.wheeled(
                        by: event.scrollingDeltaY, across: event.scrollingDeltaX,
                        precise: event.hasPreciseScrollingDeltas,
                        began: !event.phase.isDisjoint(with: [.began, .mayBegin]))
                }
                return event
            }
        }

        // ADR 0011 D384
        private func covers(_ event: NSEvent) -> Bool {
            guard let window, event.windowNumber == window.windowNumber, let scroll = watched
            else { return false }
            return scroll.bounds.contains(scroll.convert(event.locationInWindow, from: nil))
        }

        // ADR 0011 D384
        func wheeled(
            by delta: CGFloat, across sideways: CGFloat = 0, precise: Bool = false,
            began: Bool = false
        ) {
            if began {
                way = nil
                leaning = nil
                travel = 0
                send(.wheelBegan)
            }
            guard abs(delta) > abs(sideways) else { return }
            let step: LinesFollow.Toward = delta > 0 ? .top : .bottom
            if step != way {
                if leaning != step {
                    leaning = step
                    travel = 0
                }
                travel += abs(delta)
                guard !precise || travel >= Self.jitter else { return }
                way = step
            }
            leaning = nil
            travel = 0
            send(.wheel(step))
        }

        private func watching<Value>(
            _ path: KeyPath<NSScrollView, Value>, on scroll: NSScrollView
        ) -> NSKeyValueObservation {
            scroll.observe(path) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.pin() }
            }
        }

        private func listen(
            _ name: Notification.Name, on scroll: NSScrollView, as kind: Mark.Kind
        ) -> any NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: scroll, queue: nil) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.heard(kind) }
            }
        }

        // ADR 0011 D384
        func land(over seconds: TimeInterval) {
            landing = seconds
            go()
        }

        // ADR 0011 D384
        func hold() {
            landing = nil
            guard target != nil, let clip = watched?.contentView else { return }
            target = nil
            flights += 1
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                clip.animator().setBoundsOrigin(clip.bounds.origin)
            }
        }

        private func go() {
            guard let seconds = landing, let scroll = watched else { return }
            let clip = scroll.contentView
            var far = clip.bounds
            far.origin.y = scroll.documentView?.frame.maxY ?? far.maxY
            let bottom = clip.constrainBoundsRect(far).origin
            guard bottom != (target ?? clip.bounds.origin) else { return }
            flights += 1
            guard seconds > 0 else {
                target = nil
                clip.scroll(to: bottom)
                scroll.reflectScrolledClipView(clip)
                return
            }
            target = bottom
            let flight = flights
            NSAnimationContext.runAnimationGroup { context in
                context.duration = seconds
                context.timingFunction = Brand.Meeting.settle
                clip.animator().setBoundsOrigin(bottom)
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.flights == flight else { return }
                    self.target = nil
                    if let scroll = self.watched {
                        scroll.reflectScrolledClipView(scroll.contentView)
                    }
                }
            }
        }

        private func resized(_ view: NSView?) -> (any NSObjectProtocol)? {
            guard let view else { return nil }
            return NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: view, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.go() }
            }
        }

        private func stop() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers = []
            if let wheels {
                NSEvent.removeMonitor(wheels)
            }
            wheels = nil
            watches = []
            watched = nil
            landing = nil
            target = nil
        }

        private func heard(_ kind: Mark.Kind) {
            guard !posting else { return }
            scrolling = kind == .liveStarted
            send(kind)
        }

        // ADR 0011 D384
        private func scrollerMoved(_ way: LinesFollow.Toward) {
            guard let scroll = enclosingScrollView else { return }
            if !scrolling {
                posting = true
                let center = NotificationCenter.default
                center.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
                center.post(name: NSScrollView.didEndLiveScrollNotification, object: scroll)
                posting = false
            }
            send(.scroller(way))
        }

        private func send(_ kind: Mark.Kind) {
            guard let scroll = enclosingScrollView else { return }
            if kind != .liveEnded { hold() }
            marked(Mark(kind: kind, offset: scroll.contentView.bounds.origin.y))
        }

        isolated deinit { stop() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func pin() {
            guard let scroll = enclosingScrollView else { return }
            if scroll.scrollerStyle != .overlay {
                scroll.scrollerStyle = .overlay
            }
            let scroller: LinesScroller
            if let ours = scroll.verticalScroller as? LinesScroller {
                scroller = ours
            } else {
                scroller = LinesScroller()
                if let theirs = scroll.verticalScroller {
                    scroller.controlSize = theirs.controlSize
                    scroller.knobStyle = theirs.knobStyle
                }
                scroll.verticalScroller = scroller
            }
            scroller.moved = { [weak self] way in self?.scrollerMoved(way) }
        }
    }
}

// ADR 0011 D384
final class LinesScroller: NSScroller {
    var moved: (LinesFollow.Toward) -> Void = { _ in }
    private var calls = 0

    override class var isCompatibleWithOverlayScrollers: Bool { self == LinesScroller.self }

    override func setAccessibilityValue(_ value: Any?) {
        marking { super.setAccessibilityValue(value) }
    }

    override func accessibilityPerformIncrement() -> Bool {
        marking { super.accessibilityPerformIncrement() }
    }

    override func accessibilityPerformDecrement() -> Bool {
        marking { super.accessibilityPerformDecrement() }
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        marking { super.sendAction(action, to: target) }
    }

    private var scrollView: NSScrollView? {
        var view = superview
        while let next = view, !(next is NSScrollView) {
            view = next.superview
        }
        return view as? NSScrollView
    }

    private func marking<Result>(_ body: () -> Result) -> Result {
        let clip = scrollView?.contentView
        let before = clip?.bounds.origin
        calls += 1
        let result = body()
        calls -= 1
        let after = clip?.bounds.origin
        if calls == 0, let before, let after, after != before {
            moved(after.y > before.y ? .bottom : .top)
        }
        return result
    }
}
