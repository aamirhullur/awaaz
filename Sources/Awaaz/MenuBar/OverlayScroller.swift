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
                pin?.land(.catchUp)
            case .end:
                pin?.land(.jump)
            }
        }

        // ADR 0011 D384
        func moved(
            from old: LinesFollow.Place, to new: LinesFollow.Place, by mover: LinesFollow.Mover,
            in follow: inout LinesFollow
        ) {
            let recorded = pin?.mover()
            let by = mover == .person ? mover : recorded ?? mover
            let request = follow.moved(from: old, to: new, by: by)
            apply(request, following: follow.isFollowing)
        }

        func heard(
            _ mark: LinesFollow.Mark, at place: LinesFollow.Place, in follow: inout LinesFollow
        ) {
            let request = follow.heard(mark, at: place)
            apply(request, following: follow.isFollowing)
        }

        func jump(at place: LinesFollow.Place, in follow: inout LinesFollow) {
            let request = follow.jump(at: place)
            apply(request, following: follow.isFollowing)
        }
    }

    struct Mark {
        typealias Kind = LinesFollow.Mark

        let kind: Kind
        let offset: CGFloat
    }

    func makeNSView(context: Context) -> Pin {
        let pin = Pin()
        pin.marked = marked
        pin.reduceMotion = reduceMotion
        lander.attach(pin)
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
        private var observers: [any NSObjectProtocol] = []
        private var wheels: Any?
        private weak var watched: NSScrollView?
        private var scrolling = false
        private var posting = false
        private var way: LinesFollow.Toward?
        private var leaning: LinesFollow.Toward?
        private var travel: CGFloat = 0
        private var landing = LinesLanding()
        private var resizes: [any NSObjectProtocol] = []
        private weak var rows: NSView?
        private weak var clip: NSClipView?
        private var link: CADisplayLink?
        private var moves = LinesMoves()
        private var placing = false
        private var origin: CGFloat?
        private var shown = false
        private var occlusion: (any NSObjectProtocol)?
        var clock: () -> TimeInterval = CACurrentMediaTime
        var reduceMotion = false {
            didSet {
                landing.reduceMotion = reduceMotion
                if reduceMotion { landing.hurry() }
            }
        }
        static let jitter: CGFloat = 2

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            watchScroll()
        }

        // ADR 0011 D384
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                hold()
            }
            if let occlusion {
                NotificationCenter.default.removeObserver(occlusion)
            }
            occlusion = window.map { notice(NSWindow.didChangeOcclusionStateNotification, of: $0) }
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
            watchSizes()
            watches = [
                watching(\.scrollerStyle, on: scroll), watching(\.verticalScroller, on: scroll),
                scroll.observe(\.documentView) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.watchSizes() }
                },
                scroll.observe(\.contentView) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.watchSizes() }
                },
            ]
            observers = [
                listen(NSScrollView.willStartLiveScrollNotification, on: scroll, as: .liveStarted),
                listen(NSScrollView.didEndLiveScrollNotification, on: scroll, as: .liveEnded),
            ]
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
        func follow(_ on: Bool) {
            landing.follow(on, bottom: spot()?.bottom)
            run()
        }

        // ADR 0011 D384
        func land(_ kind: LinesLanding.Kind) {
            guard let spot = spot() else { return }
            landing.land(kind, at: spot.offset, bottom: spot.bottom, now: clock())
            run()
        }

        // ADR 0011 D384
        func hold() {
            landing.hold()
            run()
        }

        // ADR 0011 D384
        func mover() -> LinesFollow.Mover? {
            moves.report(flying: landing.isFlying)
        }

        // ADR 0011 D384
        func frame(at now: TimeInterval) {
            guard let spot = spot() else {
                hold()
                return
            }
            moves.frame()
            let hidden = shown && window?.isVisible != true
            let flying = landing.isFlying
            place(landing.frame(at: spot.offset, now: hidden ? .infinity : now))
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

        private func place(_ offset: CGFloat?) {
            if let offset, let scroll = watched {
                let clip = scroll.contentView
                placing = true
                clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: offset))
                scroll.reflectScrolledClipView(clip)
                placing = false
            }
            run()
        }

        private func run() {
            if landing.isFlying {
                moves.open()
            }
            if landing.isFlying, link == nil {
                shown = window?.isVisible ?? false
                guard let screen = window?.screen ?? NSScreen.main else {
                    Task { @MainActor [weak self] in self?.frame(at: .infinity) }
                    return
                }
                let link = screen.displayLink(target: self, selector: #selector(step(_:)))
                link.add(to: .main, forMode: .common)
                self.link = link
            } else if !landing.isFlying, let link {
                link.invalidate()
                self.link = nil
            }
        }

        @objc private func step(_ link: CADisplayLink) {
            frame(at: link.targetTimestamp)
        }

        private func watchSizes() {
            guard let scroll = watched else { return }
            let views = (scroll.documentView, scroll.contentView)
            guard views.0 !== rows || views.1 !== clip else { return }
            for observer in resizes {
                NotificationCenter.default.removeObserver(observer)
            }
            rows = views.0
            clip = views.1
            views.1.postsBoundsChangedNotifications = true
            origin = views.1.bounds.origin.y
            let names: [(NSView?, Notification.Name)] = [
                (views.0, NSView.frameDidChangeNotification),
                (views.1, NSView.frameDidChangeNotification),
                (views.1, NSView.boundsDidChangeNotification),
            ]
            resizes = names.compactMap { view, name in view.map { notice(name, of: $0) } }
        }

        private func notice(_ name: Notification.Name, of object: AnyObject) -> any NSObjectProtocol
        {
            NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.noticed(name) }
            }
        }

        // ADR 0011 D384
        private func noticed(_ name: Notification.Name) {
            switch name {
            case NSView.boundsDidChangeNotification:
                guard let y = clip?.bounds.origin.y, y != origin else { return }
                origin = y
                if !placing {
                    moves.move()
                }
            case NSWindow.didChangeOcclusionStateNotification:
                guard landing.isFlying, window?.occlusionState.contains(.visible) == false
                else { return }
                frame(at: .infinity)
            default:
                moves.resize()
                resized()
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
            for observer in resizes {
                NotificationCenter.default.removeObserver(observer)
            }
            resizes = []
            rows = nil
            clip = nil
            watches = []
            watched = nil
            landing.hold()
            run()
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

        isolated deinit {
            stop()
            if let occlusion {
                NotificationCenter.default.removeObserver(occlusion)
            }
        }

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
