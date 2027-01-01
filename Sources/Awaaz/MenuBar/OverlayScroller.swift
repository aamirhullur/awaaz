import AppKit
import SwiftUI

// ADR 0011 D384
struct OverlayScroller: NSViewRepresentable {
    var marked: (Mark) -> Void = { _ in }
    let lander: Lander
    var reduceMotion = false

    // ADR 0011 D384
    final class Lander {
        private weak var pin: Pin?
        private var following = true

        func attach(_ pin: Pin) {
            guard pin !== self.pin else { return }
            self.pin = pin
            pin.follow(following)
        }

        func apply(_ request: LinesFollow.Scroll, following: Bool) {
            self.following = following
            switch request {
            case .stay:
                pin?.follow(following)
            case .hold:
                pin?.hold()
                pin?.follow(following)
            case .bottom:
                pin?.land(over: Brand.Meeting.rowSeconds)
            case .end:
                pin?.land(over: Brand.Meeting.jumpSeconds)
            }
        }

        // ADR 0011 D384
        func moved(
            from old: LinesFollow.Place, to new: LinesFollow.Place, by mover: LinesFollow.Mover,
            in follow: inout LinesFollow
        ) {
            let recorded = pin?.mover()
            let by = mover == .person ? mover : recorded ?? mover
            apply(follow.moved(from: old, to: new, by: by), following: follow.isFollowing)
        }

        func heard(
            _ mark: LinesFollow.Mark, at place: LinesFollow.Place, in follow: inout LinesFollow
        ) {
            apply(follow.heard(mark, at: place), following: follow.isFollowing)
        }

        func jump(at place: LinesFollow.Place, in follow: inout LinesFollow) {
            apply(follow.jump(at: place), following: follow.isFollowing)
        }
    }

    struct Mark {
        typealias Kind = LinesFollow.Mark

        let kind: Kind
        let offset: CGFloat
    }

    func makeNSView(context: Context) -> Pin {
        let pin = Pin()
        updateNSView(pin, context: context)
        return pin
    }

    func updateNSView(_ view: Pin, context: Context) {
        view.marked = marked
        view.reduceMotion = reduceMotion
        lander.attach(view)
    }

    final class Pin: NSView {
        var marked: (Mark) -> Void = { _ in }
        private var watches: [NSKeyValueObservation] = []
        private let lives = Notices()
        private let resizes = Notices()
        private let occlusion = Notices()
        private var wheels: Any?
        private weak var watched: NSScrollView?
        private var scrolling = false
        private var posting = false
        private var way: LinesFollow.Toward?
        private var lean: CGFloat = 0
        private var landing = LinesLanding()
        private weak var rows: NSView?
        private weak var clip: NSClipView?
        private var link: CADisplayLink?
        private var moves: LinesMoves?
        private var placing = false
        private var origin: CGFloat?
        private var shown = false
        var clock: () -> TimeInterval = CACurrentMediaTime
        var reduceMotion = false {
            didSet { landing.reduceMotion = reduceMotion }
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            watchScroll()
        }

        // ADR 0011 D384
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            occlusion.stop()
            if let window {
                occlusion.hear(NSWindow.didChangeOcclusionStateNotification, of: window) {
                    [weak self] in self?.occluded()
                }
            } else {
                hold()
            }
            watchScroll()
        }

        private func watchScroll() {
            guard let scroll = enclosingScrollView else { return stop() }
            pin()
            guard scroll !== watched else { return }
            stop()
            watched = scroll
            watchSizes()
            watches = [
                watching(\.scrollerStyle, on: scroll), watching(\.verticalScroller, on: scroll),
                watching(\.documentView, on: scroll), watching(\.contentView, on: scroll),
            ]
            lives.hear(NSScrollView.willStartLiveScrollNotification, of: scroll) {
                [weak self] in self?.heard(.liveStarted)
            }
            lives.hear(NSScrollView.didEndLiveScrollNotification, of: scroll) {
                [weak self] in self?.heard(.liveEnded)
            }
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
                lean = 0
                send(.wheelBegan)
            }
            guard abs(delta) > abs(sideways) else { return }
            let step: LinesFollow.Toward = delta > 0 ? .top : .bottom
            if step != way {
                lean = lean * delta > 0 ? lean + delta : delta
                guard !precise || abs(lean) >= LinesFollow.jitter else { return }
                way = step
            }
            lean = 0
            send(.wheel(step))
        }

        private func watching<Value>(
            _ path: KeyPath<NSScrollView, Value>, on scroll: NSScrollView
        ) -> NSKeyValueObservation {
            scroll.observe(path) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    self?.pin()
                    self?.watchSizes()
                }
            }
        }

        // ADR 0011 D384
        func follow(_ on: Bool) {
            landing.follow(on, bottom: spot()?.bottom)
            run()
        }

        // ADR 0011 D384
        func land(over seconds: TimeInterval) {
            guard let spot = spot() else { return }
            landing.land(over: seconds, at: spot.offset, bottom: spot.bottom, now: clock())
            run()
        }

        // ADR 0011 D384
        func hold() {
            landing.hold()
            run()
        }

        // ADR 0011 D384
        func mover() -> LinesFollow.Mover? {
            let mover = moves?.report()
            if !landing.isFlying { moves = nil }
            return mover
        }

        // ADR 0011 D384
        func frame(at now: TimeInterval) {
            guard let spot = spot(), let scroll = watched else { return hold() }
            moves?.frame()
            let hidden = shown && window?.isVisible != true
            let flying = landing.isFlying
            if let offset = landing.frame(at: spot.offset, now: hidden ? .infinity : now) {
                let clip = scroll.contentView
                placing = true
                clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: offset))
                scroll.reflectScrolledClipView(clip)
                placing = false
            }
            run()
            if flying, !landing.isFlying {
                resized()
            }
        }

        private func resized() {
            guard let spot = spot() else { return }
            landing.resized(at: spot.offset, bottom: spot.bottom, now: clock())
            run()
        }

        private func spot() -> (offset: CGFloat, bottom: CGFloat)? {
            guard let scroll = watched else { return nil }
            let clip = scroll.contentView
            var far = clip.bounds
            far.origin.y = scroll.documentView?.frame.maxY ?? far.maxY
            return (clip.bounds.origin.y, clip.constrainBoundsRect(far).origin.y)
        }

        private func run() {
            guard landing.isFlying else {
                link?.invalidate()
                link = nil
                return
            }
            moves = moves ?? LinesMoves()
            guard link == nil else { return }
            shown = window?.isVisible ?? false
            guard let screen = window?.screen ?? NSScreen.main else {
                Task { @MainActor [weak self] in self?.frame(at: .infinity) }
                return
            }
            link = screen.displayLink(target: self, selector: #selector(step(_:)))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func step(_ link: CADisplayLink) {
            frame(at: link.targetTimestamp)
        }

        private func watchSizes() {
            guard let scroll = watched else { return }
            let clip = scroll.contentView
            guard scroll.documentView !== rows || clip !== self.clip else { return }
            resizes.stop()
            rows = scroll.documentView
            self.clip = clip
            clip.postsBoundsChangedNotifications = true
            origin = clip.bounds.origin.y
            let views: [NSView?] = [rows, clip]
            for view in views.compactMap(\.self) {
                resizes.hear(NSView.frameDidChangeNotification, of: view) { [weak self] in
                    self?.moves?.resized = true
                    self?.resized()
                }
            }
            resizes.hear(NSView.boundsDidChangeNotification, of: clip) { [weak self] in
                self?.moved()
            }
        }

        // ADR 0011 D384
        private func moved() {
            guard let y = clip?.bounds.origin.y, y != origin else { return }
            origin = y
            if !placing { moves?.moved = true }
        }

        // ADR 0011 D384
        private func occluded() {
            guard landing.isFlying, window?.occlusionState.contains(.visible) == false
            else { return }
            frame(at: .infinity)
        }

        private func stop() {
            lives.stop()
            resizes.stop()
            if let wheels { NSEvent.removeMonitor(wheels) }
            wheels = nil
            rows = nil
            clip = nil
            watches = []
            watched = nil
            hold()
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
            marked(Mark(kind: kind, offset: scroll.contentView.bounds.origin.y))
        }

        isolated deinit { stop() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func pin() {
            guard let scroll = enclosingScrollView else { return }
            if scroll.scrollerStyle != .overlay {
                scroll.scrollerStyle = .overlay
            }
            let scroller = scroll.verticalScroller as? LinesScroller ?? LinesScroller()
            if scroller !== scroll.verticalScroller {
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
        sequence(first: self as NSView, next: { $0.superview })
            .first { $0 is NSScrollView } as? NSScrollView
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
