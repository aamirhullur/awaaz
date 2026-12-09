import ApplicationServices
import AwaazCore
import CoreGraphics
import Foundation
import os

// ADR 0005 D47
final class AccessibilityWatchSystem: FieldWatchSystem {
    static let elementNotifications = [
        kAXValueChangedNotification, kAXSelectedTextChangedNotification,
        kAXUIElementDestroyedNotification,
    ]
    static let appNotifications = [
        kAXFocusedUIElementChangedNotification, kAXApplicationActivatedNotification,
        kAXApplicationDeactivatedNotification,
    ]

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
        AccessibilityFocusReader.focusedUIElementOfAnyApp().flatMap(AccessibilityWatchedField.init)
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
            // ADR 0005 D48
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
    // ADR 0005 D49
    Unmanaged<AccessibilityWatchSystem>.fromOpaque(refcon).takeUnretainedValue()
        .notify(element, notification as String)
}

final class SystemInputClock: InputClock {
    private let keys: PersonKeys

    init(keys: PersonKeys) {
        self.keys = keys
    }

    var now: Double {
        ProcessInfo.processInfo.systemUptime
    }

    func lastInput() -> Double {
        let types: [CGEventType] = [.leftMouseDown, .rightMouseDown]
        let sinceClick =
            types.map {
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
            }.min() ?? .infinity
        return max(keys.lastDown, now - sinceClick)
    }

    func keyDownCount() -> UInt32 {
        keys.downs
    }

    func watchKeys(_ watched: Bool) {
        keys.watch(watched)
    }
}
