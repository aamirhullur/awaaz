import AppKit
import SwiftUI

// ADR 0011 D384
struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Pin {
        Pin()
    }

    func updateNSView(_ view: Pin, context: Context) {}

    final class Pin: NSView {
        private var watch: NSKeyValueObservation?
        private weak var watched: NSScrollView?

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
                watch = nil
                watched = nil
                return
            }
            pin()
            PanelProbe.watch(scroll)
            guard scroll !== watched else { return }
            watched = scroll
            watch = scroll.observe(\.scrollerStyle) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.pin() }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func pin() {
            guard let scroll = enclosingScrollView, scroll.scrollerStyle != .overlay else { return }
            scroll.scrollerStyle = .overlay
        }
    }
}
