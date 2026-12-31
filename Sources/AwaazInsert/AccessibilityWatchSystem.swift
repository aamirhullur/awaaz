import AppKit
import ApplicationServices
import AwaazCore
import CoreGraphics
import Foundation
import os

// ADR 0005 D47
final class AccessibilityWatchSystem: FieldWatchSystem {
    private struct Observed {
        let observer: AXObserver
        let app: AXUIElement
        var fields: [AccessibilityWatchedField] = []
    }

    var handler: ((FieldEvent) -> Void)?
    private var observed: [pid_t: Observed] = [:]
    private let runLoop = CFRunLoopGetCurrent()
    private let fieldEvents: [String: (any WatchableField) -> FieldEvent] = [
        kAXValueChangedNotification: { .valueChanged($0) },
        kAXSelectedTextChangedNotification: { .selectionChanged($0) },
        kAXUIElementDestroyedNotification: { .destroyed($0) },
    ]
    private let appEvents: [String: (pid_t) -> FieldEvent] = [
        kAXFocusedUIElementChangedNotification: { .focusChanged($0) },
        kAXApplicationActivatedNotification: { .appActivated($0) },
        kAXApplicationDeactivatedNotification: { .appDeactivated($0) },
    ]

    init() {}

    // ADR 0005 D255
    func focusedField() -> (any WatchableField)? {
        frontmostPID().flatMap(AccessibilityStart.app)
            .flatMap(AccessibilityFocusReader.focusedUIElement(in:))
            .flatMap(AccessibilityWatchedField.init)
    }

    // ADR 0005 D255
    func frontmostPID() -> pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    func observe(_ field: any WatchableField) {
        guard let field = field as? AccessibilityWatchedField,
            var entry = observed[field.pid] ?? observedApp(field.pid)
        else { return }
        if !entry.fields.contains(where: { $0.isSame(as: field) }) {
            add(fieldEvents.keys, to: field.element, observer: entry.observer)
        }
        entry.fields.append(field)
        observed[field.pid] = entry
    }

    private func observedApp(_ pid: pid_t) -> Observed? {
        var created: AXObserver?
        guard let app = AccessibilityStart.app(pid),
            AXObserverCreate(pid, accessibilityWatchCallback, &created) == .success,
            let observer = created
        else {
            Log.watch.notice("no observer for pid \(pid), polling instead")
            return nil
        }
        add(appEvents.keys, to: app, observer: observer)
        CFRunLoopAddSource(runLoop, AXObserverGetRunLoopSource(observer), .commonModes)
        return Observed(observer: observer, app: app)
    }

    func unobserve(_ field: any WatchableField) {
        guard let field = field as? AccessibilityWatchedField, var entry = observed[field.pid],
            let index = entry.fields.firstIndex(where: { $0.isSame(as: field) })
        else { return }
        entry.fields.remove(at: index)
        if !entry.fields.contains(where: { $0.isSame(as: field) }) {
            remove(fieldEvents.keys, from: field.element, observer: entry.observer)
        }
        observed[field.pid] = entry.fields.isEmpty ? nil : entry
        guard entry.fields.isEmpty else { return }
        remove(appEvents.keys, from: entry.app, observer: entry.observer)
        CFRunLoopRemoveSource(runLoop, AXObserverGetRunLoopSource(entry.observer), .commonModes)
    }

    private func add(
        _ names: some Sequence<String>, to element: AXUIElement, observer: AXObserver
    ) {
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in names {
            AXObserverAddNotification(observer, element, name as CFString, refcon)
        }
    }

    private func remove(
        _ names: some Sequence<String>, from element: AXUIElement, observer: AXObserver
    ) {
        for name in names {
            AXObserverRemoveNotification(observer, element, name as CFString)
        }
    }

    fileprivate func notify(_ element: AXUIElement, _ name: String) {
        if let event = appEvents[name] {
            if let pid = AccessibilityLandingFinder.owner(of: element) { handler?(event(pid)) }
        } else if let event = fieldEvents[name] {
            var field = AccessibilityWatchedField(element)
            // ADR 0005 D48
            if field == nil, name == kAXUIElementDestroyedNotification {
                field = observed.values.lazy.flatMap(\.fields)
                    .first { CFEqual($0.element, element) }
            }
            if let field { handler?(event(field)) }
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
        func since(_ click: CGEventType) -> Double {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: click)
        }
        return max(keys.lastDown, now - min(since(.leftMouseDown), since(.rightMouseDown)))
    }

    func keyDownCount() -> UInt32 {
        keys.downs
    }

    func watchKeys(_ watched: Bool) {
        keys.watch(watched)
    }
}
