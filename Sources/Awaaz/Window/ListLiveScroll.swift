import AppKit
import SwiftUI

// ADR 0011 D166
struct ListLiveScroll: NSViewRepresentable {
    let scrolled: () -> Void

    func makeNSView(context: Context) -> ListTableProbe {
        let watcher = context.coordinator
        let probe = ListTableProbe()
        probe.found = { table in watcher.watch(table.enclosingScrollView) }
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
        private weak var watched: NSScrollView?
        private var observer: (any NSObjectProtocol)?

        init(scrolled: @escaping () -> Void) {
            self.scrolled = scrolled
        }

        func watch(_ scroll: NSScrollView?) {
            guard let scroll, scroll !== watched else { return }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            watched = scroll
            observer = NotificationCenter.default.addObserver(
                forName: NSScrollView.didLiveScrollNotification, object: scroll, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scrolled() }
            }
        }

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
