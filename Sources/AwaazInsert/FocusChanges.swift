import ApplicationServices
import Foundation

// ADR 0005 D251
@MainActor
final class FocusChanges {
    private let observer: AXObserver
    private let app: AXUIElement
    private let sink: FocusChangeSink

    static func stream(in pid: pid_t) -> AsyncStream<Void> {
        let (changes, changed) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        guard let watch = FocusChanges(pid: pid, sink: FocusChangeSink(changed)) else {
            changed.finish()
            return changes
        }
        changed.onTermination = { _ in
            Task { @MainActor in watch.stop() }
        }
        return changes
    }

    private init?(pid: pid_t, sink: FocusChangeSink) {
        var created: AXObserver?
        guard AXObserverCreate(pid, focusChangeCallback, &created) == .success,
            let observer = created
        else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AccessibilityFocusReader.messagingTimeout)
        guard
            AXObserverAddNotification(
                observer, app, kAXFocusedUIElementChangedNotification as CFString,
                Unmanaged.passUnretained(sink).toOpaque()) == .success
        else { return nil }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        self.app = app
        self.sink = sink
    }

    private func stop() {
        AXObserverRemoveNotification(
            observer, app, kAXFocusedUIElementChangedNotification as CFString)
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
