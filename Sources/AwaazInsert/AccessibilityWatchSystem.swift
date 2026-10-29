import ApplicationServices
import CoreGraphics
import Foundation
import os

/// `FieldWatchSystem` over the Accessibility API: the focused element, and one AXObserver per
/// watched app whose run loop source sits on the thread that created this system, which must be
/// the watcher's. It never switches an app's tree on; the focus reader already did at arm time.
final class AccessibilityWatchSystem: FieldWatchSystem {
    /// What is asked of each watched element.
    static let elementNotifications = [
        kAXValueChangedNotification, kAXSelectedTextChangedNotification,
        kAXUIElementDestroyedNotification,
    ]
    /// What is asked of each watched app.
    static let appNotifications = [
        kAXFocusedUIElementChangedNotification, kAXApplicationActivatedNotification,
        kAXApplicationDeactivatedNotification,
    ]

    /// One app's observer and the elements it watches, each with how many watches hold it.
    private struct Observed {
        var observer: AXObserver
        var app: AXUIElement
        var elements: [(field: AccessibilityWatchedField, holds: Int)]
    }

    var handler: ((FieldEvent) -> Void)?
    private var observed: [pid_t: Observed] = [:]
    private let runLoop = CFRunLoopGetCurrent()

    init() {}

    func focusedField() -> (any WatchableField)? {
        AccessibilityFocusReader.focusedUIElement().flatMap(AccessibilityWatchedField.init)
    }

    func frontmostPID() -> pid_t? {
        guard
            let app = AccessibilityFocusReader.element(
                AccessibilityFocusReader.systemWide(), kAXFocusedApplicationAttribute)
        else { return nil }
        var pid: pid_t = 0
        return AXUIElementGetPid(app, &pid) == .success ? pid : nil
    }

    func observe(_ field: any WatchableField) -> Bool {
        guard let field = field as? AccessibilityWatchedField else { return false }
        let pid = field.pid
        if var entry = observed[pid] {
            if let index = entry.elements.firstIndex(where: { $0.field.isSame(as: field) }) {
                entry.elements[index].holds += 1
                observed[pid] = entry
                return true
            }
            let added = add(Self.elementNotifications, to: field.element, observer: entry.observer)
            entry.elements.append((field, 1))
            observed[pid] = entry
            return added
        }
        var created: AXObserver?
        guard AXObserverCreate(pid, accessibilityWatchCallback, &created) == .success,
            let observer = created
        else {
            Log.watch.notice("no observer for pid \(pid), polling instead")
            return false
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AccessibilityFocusReader.messagingTimeout)
        _ = add(Self.appNotifications, to: app, observer: observer)
        let added = add(Self.elementNotifications, to: field.element, observer: observer)
        CFRunLoopAddSource(runLoop, AXObserverGetRunLoopSource(observer), .commonModes)
        observed[pid] = Observed(observer: observer, app: app, elements: [(field, 1)])
        return added
    }

    func unobserve(_ field: any WatchableField) {
        guard let field = field as? AccessibilityWatchedField, var entry = observed[field.pid],
            let index = entry.elements.firstIndex(where: { $0.field.isSame(as: field) })
        else { return }
        entry.elements[index].holds -= 1
        if entry.elements[index].holds == 0 {
            for name in Self.elementNotifications {
                AXObserverRemoveNotification(entry.observer, field.element, name as CFString)
            }
            entry.elements.remove(at: index)
        }
        guard entry.elements.isEmpty else {
            observed[field.pid] = entry
            return
        }
        for name in Self.appNotifications {
            AXObserverRemoveNotification(entry.observer, entry.app, name as CFString)
        }
        CFRunLoopRemoveSource(runLoop, AXObserverGetRunLoopSource(entry.observer), .commonModes)
        observed[field.pid] = nil
    }

    /// Registers each notification; true when every one took.
    private func add(_ names: [String], to element: AXUIElement, observer: AXObserver) -> Bool {
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var all = true
        for name in names {
            let result = AXObserverAddNotification(observer, element, name as CFString, refcon)
            if result != .success, result != .notificationAlreadyRegistered {
                all = false
            }
        }
        return all
    }

    fileprivate func notify(_ element: AXUIElement, _ name: String) {
        guard let handler else { return }
        if Self.appNotifications.contains(name) {
            var pid: pid_t = 0
            guard AXUIElementGetPid(element, &pid) == .success else { return }
            switch name {
            case kAXApplicationActivatedNotification: handler(.appActivated(pid))
            case kAXApplicationDeactivatedNotification: handler(.appDeactivated(pid))
            default: handler(.focusChanged(pid))
            }
            return
        }
        guard let field = AccessibilityWatchedField(element) else {
            // A destroyed element may no longer report its process: match it by identity.
            if name == kAXUIElementDestroyedNotification {
                for entry in observed.values {
                    for held in entry.elements where CFEqual(held.field.element, element) {
                        handler(.destroyed(held.field))
                    }
                }
            }
            return
        }
        switch name {
        case kAXValueChangedNotification: handler(.valueChanged(field))
        case kAXSelectedTextChangedNotification: handler(.selectionChanged(field))
        case kAXUIElementDestroyedNotification: handler(.destroyed(field))
        default: break
        }
    }
}

private func accessibilityWatchCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    // The system outlives every observer it registered, so the unretained pointer stays valid.
    Unmanaged<AccessibilityWatchSystem>.fromOpaque(refcon).takeUnretainedValue()
        .notify(element, notification as String)
}

/// `InputClock` over the uptime clock and the session's event source state.
final class SystemInputClock: InputClock {
    init() {}

    var now: Double {
        ProcessInfo.processInfo.systemUptime
    }

    func secondsSinceInput() -> Double {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown]
        return types.map {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
        }.min() ?? .infinity
    }

    func keyDownCount() -> UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }
}
