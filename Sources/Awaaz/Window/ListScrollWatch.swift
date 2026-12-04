import AppKit
import SwiftUI

// ADR 0011 D166
struct ListScrollWatch: NSViewRepresentable {
    let scrolled: () -> Void

    func makeNSView(context: Context) -> ListTableProbe {
        let watcher = context.coordinator
        let probe = ListTableProbe()
        probe.found = { table in watcher.watch(table) }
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
        private weak var table: NSTableView?
        private var origin = CGPoint.zero
        private var observers: [any NSObjectProtocol] = []
        private var keys: Any?
        private var navigatingByKey = false

        init(scrolled: @escaping () -> Void) {
            self.scrolled = scrolled
        }

        func watch(_ table: NSTableView) {
            guard self.table !== table, let scroll = table.enclosingScrollView else { return }
            stop()
            self.table = table
            let clip = scroll.contentView
            origin = clip.bounds.origin
            clip.postsBoundsChangedNotifications = true
            observers = [
                observe(NSScrollView.didLiveScrollNotification, on: scroll),
                observe(NSView.boundsDidChangeNotification, on: clip),
            ]
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.beginKeyboardScroll(event)
                return event
            }
        }

        private func observe(_ name: Notification.Name, on view: NSView) -> any NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: view, queue: nil) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.changed(name) }
            }
        }

        private func beginKeyboardScroll(_ event: NSEvent) {
            guard let table, let window = table.window, event.windowNumber == window.windowNumber,
                let responder = window.firstResponder as? NSView,
                responder === table || responder.isDescendant(of: table),
                let key = event.charactersIgnoringModifiers?.unicodeScalars.first,
                Self.navigationKeys.contains(Int(key.value))
            else { return }
            navigatingByKey = true
            NextWake.perform { [weak self] in self?.navigatingByKey = false }
        }

        private static let navigationKeys: Set<Int> = [
            NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSPageUpFunctionKey,
            NSPageDownFunctionKey, NSHomeFunctionKey, NSEndFunctionKey,
        ]

        private func changed(_ name: Notification.Name) {
            if name == NSScrollView.didLiveScrollNotification {
                scrolled()
                return
            }
            guard let clip = table?.enclosingScrollView?.contentView, clip.bounds.origin != origin
            else { return }
            let clamped = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size))
            origin = clip.bounds.origin
            if navigatingByKey, clamped.origin != origin {
                scrolled()
            }
        }

        private func stop() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers = []
            if let keys { NSEvent.removeMonitor(keys) }
            keys = nil
            navigatingByKey = false
        }

        isolated deinit { stop() }
    }
}
