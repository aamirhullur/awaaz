import AppKit
import SwiftUI

// ADR 0011 D384
struct OverlayScroller: NSViewRepresentable {
    var marked: (Mark) -> Void = { _ in }

    struct Mark {
        enum Kind {
            case liveStarted
            case liveEnded
            case scroller
            case key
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
        private var watch: NSKeyValueObservation?
        private var observers: [any NSObjectProtocol] = []
        private weak var watched: NSScrollView?
        private var scrolling = false
        private var posting = false
        private var keyFrom: NSPoint?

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
            PanelProbe.watch(scroll)
            pin()
            guard scroll !== watched else { return }
            stop()
            watched = scroll
            watch = scroll.observe(\.scrollerStyle) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.pin() }
            }
            observers = [
                listen(NSScrollView.willStartLiveScrollNotification, on: scroll) { pin, _ in
                    pin.heard(.liveStarted)
                },
                listen(NSScrollView.didEndLiveScrollNotification, on: scroll) { pin, _ in
                    pin.heard(.liveEnded)
                },
                listen(MeetingWindow.keyGoes) { $0.key(goes: $1) },
                listen(MeetingWindow.keyWent) { $0.key(went: $1) },
            ]
        }

        private func listen(
            _ name: Notification.Name, on object: NSObject? = nil,
            _ heard: @escaping @MainActor @Sendable (Pin, NSWindow?) -> Void
        ) -> any NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) {
                [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated {
                    guard let self else { return }
                    heard(self, window)
                }
            }
        }

        private func stop() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers = []
            watch = nil
            watched = nil
        }

        private func heard(_ kind: Mark.Kind) {
            guard !posting else { return }
            scrolling = kind == .liveStarted
            send(kind)
        }

        // ADR 0011 D384
        private func key(goes window: NSWindow?) {
            guard let scroll = watched, window != nil, window === scroll.window else { return }
            keyFrom = scroll.contentView.bounds.origin
        }

        private func key(went window: NSWindow?) {
            guard let scroll = watched, window != nil, window === scroll.window,
                let from = keyFrom
            else { return }
            keyFrom = nil
            let moves = scroll.contentView.bounds.origin != from
            let responder = window?.firstResponder
            PanelProbe.note(
                "key moves \(moves) from \(from.y) to \(scroll.contentView.bounds.origin.y)"
                    + " responder \(responder.map { "\(type(of: $0))" } ?? "none")"
                    + " inside \((responder as? NSView)?.isDescendant(of: scroll) ?? false)"
                    + " full keyboard \(NSApp?.isFullKeyboardAccessEnabled ?? false)")
            if moves { stepped(.key) }
        }

        // ADR 0011 D384
        private func stepped(_ kind: Mark.Kind) {
            guard let scroll = enclosingScrollView else { return }
            if !scrolling {
                PanelProbe.note("\(kind) posts a live scroll")
                posting = true
                let center = NotificationCenter.default
                center.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
                center.post(name: NSScrollView.didEndLiveScrollNotification, object: scroll)
                posting = false
            }
            send(kind)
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
                PanelProbe.note(
                    "scroller \(scroll.verticalScroller.map { "\(type(of: $0))" } ?? "none")"
                        + " replaced in \(type(of: scroll))")
                scroll.verticalScroller = scroller
            }
            scroller.moved = { [weak self] in self?.stepped(.scroller) }
        }
    }
}

// ADR 0011 D384
final class LinesScroller: NSScroller {
    var moved: () -> Void = {}
    private var calls = 0

    override class var isCompatibleWithOverlayScrollers: Bool { self == LinesScroller.self }

    override func setAccessibilityValue(_ value: Any?) {
        marking("value set \(value.map { "\($0)" } ?? "nil")") {
            super.setAccessibilityValue(value)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        marking("increment") { super.accessibilityPerformIncrement() }
    }

    override func accessibilityPerformDecrement() -> Bool {
        marking("decrement") { super.accessibilityPerformDecrement() }
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        marking("action \(hitPart.rawValue)") { super.sendAction(action, to: target) }
    }

    private var scrollView: NSScrollView? {
        var view = superview
        while let next = view, !(next is NSScrollView) {
            view = next.superview
        }
        return view as? NSScrollView
    }

    private func marking<Result>(_ call: String, _ body: () -> Result) -> Result {
        let clip = scrollView?.contentView
        let before = clip?.bounds.origin
        calls += 1
        let result = body()
        calls -= 1
        let moves = clip?.bounds.origin != before
        PanelProbe.note("scroller \(call) moves \(moves) outer \(calls == 0)")
        if calls == 0, moves { moved() }
        return result
    }
}
