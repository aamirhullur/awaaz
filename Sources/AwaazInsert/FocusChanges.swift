import ApplicationServices
import Foundation

// ADR 0005 D251
@MainActor
final class FocusChanges {
    private let observer: AXObserver
    private let app: AXUIElement
    private let sink: FocusChangeSink
    private let notifications: [String]

    static func stream(
        in pid: pid_t, notifications: [String] = [kAXFocusedUIElementChangedNotification]
    ) -> AsyncStream<Void> {
        let (changes, changed) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        guard
            let watch = FocusChanges(
                pid: pid, notifications: notifications, sink: FocusChangeSink(changed))
        else {
            changed.finish()
            return changes
        }
        changed.onTermination = { _ in
            Task { @MainActor in watch.stop() }
        }
        return changes
    }

    private init?(pid: pid_t, notifications: [String], sink: FocusChangeSink) {
        var created: AXObserver?
        guard AXObserverCreate(pid, focusChangeCallback, &created) == .success,
            let observer = created
        else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AccessibilityFocusReader.messagingTimeout)
        let added = notifications.filter {
            AXObserverAddNotification(
                observer, app, $0 as CFString, Unmanaged.passUnretained(sink).toOpaque())
                == .success
        }
        guard !added.isEmpty else { return nil }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        self.app = app
        self.sink = sink
        self.notifications = added
    }

    private func stop() {
        for notification in notifications {
            AXObserverRemoveNotification(observer, app, notification as CFString)
        }
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}

private final class FocusChangeSink: Sendable {
    let changed: AsyncStream<Void>.Continuation

    init(_ changed: AsyncStream<Void>.Continuation) {
        self.changed = changed
    }
}

private func focusChangeCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    Unmanaged<FocusChangeSink>.fromOpaque(refcon).takeUnretainedValue().changed.yield()
}
