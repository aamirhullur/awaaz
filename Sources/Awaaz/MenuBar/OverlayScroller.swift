import AppKit
import SwiftUI

// ADR 0011 D384
struct OverlayScroller: NSViewRepresentable {
    var marked: (Mark) -> Void = { _ in }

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
        return pin
    }

    func updateNSView(_ view: Pin, context: Context) {
        view.marked = marked
    }

    final class Pin: NSView {
        var marked: (Mark) -> Void = { _ in }
        private var watches: [NSKeyValueObservation] = []
        private var observers: [any NSObjectProtocol] = []
        private var wheels: Any?
        private weak var watched: NSScrollView?
        private var scrolling = false
        private var posting = false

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
            ]
            wheels = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                if let self, event.windowNumber == self.window?.windowNumber {
                    self.wheeled(by: event.scrollingDeltaY)
                }
                return event
            }
        }

        // ADR 0011 D384
        func wheeled(
            by delta: CGFloat, across sideways: CGFloat = 0, precise: Bool = false,
            began: Bool = false
        ) {
            guard delta != 0 else { return }
            send(.wheel(delta > 0 ? .top : .bottom))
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
