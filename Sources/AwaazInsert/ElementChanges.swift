import ApplicationServices

// ADR 0005 D251
/// Each time an element posts one of some Accessibility notifications, until the stream is dropped.
final class ElementChanges: @unchecked Sendable {
    private let observer: AXObserver
    private let element: AXUIElement
    private let notifications: [String]
    private let pid: pid_t
    private let sink: ElementChangeSink

    /// Each notification element posts from the list; it ends at once when none can be watched. Adding them asks element's app, so call it where AccessibilityRequests puts that app's requests.
    static func stream(of element: AXUIElement, posting notifications: [String]) -> AsyncStream<
        Void
    > {
        let (changes, changed) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        guard
            let watch = ElementChanges(
                element: element, notifications: notifications, sink: ElementChangeSink(changed))
        else {
            changed.finish()
            return changes
        }
        changed.onTermination = { _ in
            Task { @MainActor in
                watch.leaveRunLoop()
                await AccessibilityRequests.ask(watch.pid) { watch.removeNotifications() }
            }
        }
        return changes
    }

    private init?(element: AXUIElement, notifications: [String], sink: ElementChangeSink) {
        var pid: pid_t = 0
        var created: AXObserver?
        guard AXUIElementGetPid(element, &pid) == .success,
            AXObserverCreate(pid, elementChangeCallback, &created) == .success,
            let observer = created
        else { return nil }
        let added = notifications.filter {
            AXObserverAddNotification(
                observer, element, $0 as CFString, Unmanaged.passUnretained(sink).toOpaque())
                == .success
        }
        guard !added.isEmpty else { return nil }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        self.element = element
        self.notifications = added
        self.pid = pid
        self.sink = sink
    }

    private func leaveRunLoop() {
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func removeNotifications() {
        for notification in notifications {
            AXObserverRemoveNotification(observer, element, notification as CFString)
        }
    }
}

private final class ElementChangeSink: Sendable {
    let changed: AsyncStream<Void>.Continuation

    init(_ changed: AsyncStream<Void>.Continuation) {
        self.changed = changed
    }
}

private func elementChangeCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    Unmanaged<ElementChangeSink>.fromOpaque(refcon).takeUnretainedValue().changed.yield()
}
