import AppKit
import SwiftUI

// ADR 0011 D166
struct ListScrollWatch: NSViewRepresentable {
    let scrolled: () -> Void

    func makeNSView(context: Context) -> ListTableProbe {
        let watcher = context.coordinator
        let probe = ListTableProbe()
        probe.found = { table in watcher.watch(table.enclosingScrollView?.contentView) }
        return probe
    }

    func updateNSView(_ view: ListTableProbe, context: Context) {
        context.coordinator.scrolled = scrolled
        view.find()
    }

    func makeCoordinator() -> Watcher {
        Watcher(scrolled: scrolled)
    }

    final class Watcher {
        var scrolled: () -> Void
        private weak var watched: NSClipView?
        private var origin = CGPoint.zero
        private var observer: (any NSObjectProtocol)?

        init(scrolled: @escaping () -> Void) {
            self.scrolled = scrolled
        }

        func watch(_ clip: NSClipView?) {
            guard let clip, clip !== watched else { return }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            watched = clip
            origin = clip.bounds.origin
            clip.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clip, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.moved() }
            }
        }

        private func moved() {
            guard let clip = watched, clip.bounds.origin != origin else { return }
            let clamped = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size))
            origin = clip.bounds.origin
            if clamped.origin != origin { scrolled() }
        }

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
