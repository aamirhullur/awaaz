import ApplicationServices

// ADR 0005 D251
final class ElementChanges: @unchecked Sendable {
    private let observer: AXObserver
    private let element: AXUIElement
    private var notifications: [String]
    private let pid: pid_t
    fileprivate let changed: AsyncStream<Void>.Continuation

    static func stream(
        of element: AXUIElement, posting notifications: [String]
    ) -> AsyncStream<Void> {
        let (changes, changed) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        guard let watch = ElementChanges(element, notifications, changed) else {
            changed.finish()
            return changes
        }
        changed.onTermination = { _ in
            Task { @MainActor in
                CFRunLoopRemoveSource(
                    CFRunLoopGetMain(), AXObserverGetRunLoopSource(watch.observer), .commonModes)
                await AccessibilityRequests.ask(watch.pid) { watch.removeNotifications() }
            }
        }
        return changes
    }

    private init?(
        _ element: AXUIElement, _ notifications: [String],
        _ changed: AsyncStream<Void>.Continuation
    ) {
        var created: AXObserver?
        guard let pid = AccessibilityLandingFinder.owner(of: element),
            AXObserverCreate(pid, elementChangeCallback, &created) == .success,
            let observer = created
        else { return nil }
        self.observer = observer
        self.element = element
        self.notifications = notifications
        self.pid = pid
        self.changed = changed
        self.notifications = notifications.filter {
            AXObserverAddNotification(
                observer, element, $0 as CFString, Unmanaged.passUnretained(self).toOpaque())
                == .success
        }
        guard !self.notifications.isEmpty else { return nil }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func removeNotifications() {
        for notification in notifications {
            AXObserverRemoveNotification(observer, element, notification as CFString)
        }
    }
}

private func elementChangeCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    Unmanaged<ElementChanges>.fromOpaque(refcon).takeUnretainedValue().changed.yield()
}
