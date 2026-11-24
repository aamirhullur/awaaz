import ApplicationServices

// ADR 0005 D251
final class ElementChanges: @unchecked Sendable {
    private let observer: AXObserver
    private let element: AXUIElement
    private let notification: CFString
    private let pid: pid_t
    private let sink: ElementChangeSink

    static func stream(of element: AXUIElement, posting notification: String) -> AsyncStream<Void> {
        let (changes, changed) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        guard
            let watch = ElementChanges(
                element: element, notification: notification as CFString,
                sink: ElementChangeSink(changed))
        else {
            changed.finish()
            return changes
        }
        changed.onTermination = { _ in
            Task { @MainActor in
                watch.leaveRunLoop()
                await AccessibilityRequests.ask(watch.pid) { watch.removeNotification() }
            }
        }
        return changes
    }

    private init?(element: AXUIElement, notification: CFString, sink: ElementChangeSink) {
        var pid: pid_t = 0
        var created: AXObserver?
        guard AXUIElementGetPid(element, &pid) == .success,
            AXObserverCreate(pid, elementChangeCallback, &created) == .success,
            let observer = created,
            AXObserverAddNotification(
                observer, element, notification, Unmanaged.passUnretained(sink).toOpaque())
                == .success
        else { return nil }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        self.element = element
        self.notification = notification
        self.pid = pid
        self.sink = sink
    }

    private func leaveRunLoop() {
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func removeNotification() {
        AXObserverRemoveNotification(observer, element, notification)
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
