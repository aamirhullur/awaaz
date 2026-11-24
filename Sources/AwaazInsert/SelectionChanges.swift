import ApplicationServices

// ADR 0005 D251
@MainActor
final class SelectionChanges {
    private let observer: AXObserver
    private let element: AXUIElement
    private let sink: SelectionChangeSink

    static func stream(of element: AXUIElement?) -> AsyncStream<Range<Int>?> {
        let (selections, changed) = AsyncStream<Range<Int>?>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        guard let element else {
            changed.finish()
            return selections
        }
        let watch = SelectionChanges(element: element, sink: SelectionChangeSink(changed))
        changed.yield(AccessibilityFocusReader.selectedRange(element))
        guard let watch else {
            changed.finish()
            return selections
        }
        changed.onTermination = { _ in
            Task { @MainActor in watch.stop() }
        }
        return selections
    }

    private init?(element: AXUIElement, sink: SelectionChangeSink) {
        var pid: pid_t = 0
        var created: AXObserver?
        guard AXUIElementGetPid(element, &pid) == .success,
            AXObserverCreate(pid, selectionChangeCallback, &created) == .success,
            let observer = created,
            AXObserverAddNotification(
                observer, element, kAXSelectedTextChangedNotification as CFString,
                Unmanaged.passUnretained(sink).toOpaque()) == .success
        else { return nil }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        self.element = element
        self.sink = sink
    }

    private func stop() {
        AXObserverRemoveNotification(
            observer, element, kAXSelectedTextChangedNotification as CFString)
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}

private final class SelectionChangeSink: Sendable {
    let changed: AsyncStream<Range<Int>?>.Continuation

    init(_ changed: AsyncStream<Range<Int>?>.Continuation) {
        self.changed = changed
    }
}

private func selectionChangeCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
    Unmanaged<SelectionChangeSink>.fromOpaque(refcon).takeUnretainedValue().changed.yield(
        AccessibilityFocusReader.selectedRange(element))
}
