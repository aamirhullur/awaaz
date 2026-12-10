import ApplicationServices
import AwaazCore
import os

// ADR 0005 D213
/// Reads the focused element through the Accessibility API.
public struct AccessibilityFocusReader: FocusReading {
    static let messagingTimeout: Float = 0.2
    static let manualAccessibility = "AXManualAccessibility"

    private let seen = SeenProcesses()

    public init() {}

    public func snapshot() -> FocusSnapshot? {
        focusedElement()?.snapshot
    }

    // ADR 0006 D46
    public func snapshot(front: pid_t?) -> FocusSnapshot? {
        focusedElement(front: front)?.snapshot
    }

    public func surroundings() -> CaretSurroundings? {
        Self.focusedUIElement().flatMap(AccessibilityWatchedField.init).flatMap(
            CaretSurroundings.read(from:))
    }

    func focusedElement(front: pid_t? = nil) -> FocusedElement? {
        guard let app = Self.focusedApplication(front: front) else { return nil }
        enableTreeIfFirstSeen(app)
        return Self.focusedUIElement(in: app).flatMap(Self.describe)
    }

    static func focusedUIElement() -> AXUIElement? {
        focusedApplication().flatMap(focusedUIElement(in:))
    }

    // ADR 0005 D254
    static func focusedApplication(front: pid_t? = nil) -> AXUIElement? {
        guard let focused = element(systemWide(), kAXFocusedApplicationAttribute) else {
            return nil
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(focused, &pid) == .success else { return nil }
        let typing = typingIn(holding: pid, front: front)
        guard typing != getpid() || pthread_main_np() != 0 else { return nil }
        guard typing != pid else {
            AXUIElementSetMessagingTimeout(focused, messagingTimeout)
            return focused
        }
        let app = AXUIElementCreateApplication(typing)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        return app
    }

    // ADR 0006 D46
    static func typingIn(holding pid: pid_t, front: pid_t?, own: pid_t = getpid()) -> pid_t {
        guard pid == own, let front, front != own else { return pid }
        return front
    }

    static func focusedUIElement(in app: AXUIElement) -> AXUIElement? {
        guard let element = Self.element(app, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    static func focusedUIElementOfAnyApp(_ system: AXUIElement = systemWide()) -> AXUIElement? {
        guard let element = Self.element(system, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    static func systemWide() -> AXUIElement {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        return system
    }

    // ADR 0005 D43
    static func describe(_ element: AXUIElement) -> FocusedElement? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        let value: FocusedElement.Value =
            switch Self.attribute(element, kAXValueAttribute) {
            case nil: .none
            case is String: .text
            default: .other
            }
        let caret = Self.caret(element)
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return FocusedElement(
            pid: pid,
            role: Self.string(element, kAXRoleAttribute),
            subrole: Self.string(element, kAXSubroleAttribute),
            value: value,
            isValueSettable: Self.isSettable(element, kAXValueAttribute),
            isSelectedTextSettable: Self.isSettable(element, kAXSelectedTextAttribute),
            caret: caret,
            frame: Self.frame(element).map {
                FocusedElement.appKitRect(fromAccessibility: $0, primaryHeight: primaryHeight)
            },
            caretFrame: caret.flatMap { Self.bounds(element, at: $0) }.map {
                FocusedElement.appKitRect(fromAccessibility: $0, primaryHeight: primaryHeight)
            })
    }

    private func enableTreeIfFirstSeen(_ app: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success, seen.firstSighting(of: pid) else {
            return
        }
        let result = AXUIElementSetAttributeValue(
            app, Self.manualAccessibility as CFString, kCFBooleanTrue)
        Log.insert.debug("manual accessibility for pid \(pid) answered \(result.rawValue)")
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        // ADR 0005 D44
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    static func page(containing element: AXUIElement) -> AXUIElement? {
        var current = element
        for _ in 0..<64 {
            guard let parent = Self.element(current, kAXParentAttribute) else { return nil }
            AXUIElementSetMessagingTimeout(parent, messagingTimeout)
            if string(parent, kAXRoleAttribute) == FocusedElement.webAreaRole { return parent }
            current = parent
        }
        return nil
    }

    static func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return result == .success && settable.boolValue
    }

    // ADR 0005 D45
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let position = axValue(attribute(element, kAXPositionAttribute), .cgPoint),
            let size = axValue(attribute(element, kAXSizeAttribute), .cgSize)
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent)
        else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    // ADR 0005 D46
    static func bounds(_ element: AXUIElement, at caret: Int) -> CGRect? {
        var range = CFRange(location: caret, length: 0)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var value: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                element, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value)
                == .success,
            let bounds = axValue(value, .cgRect)
        else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(bounds, .cgRect, &rect) else { return nil }
        return rect
    }

    private static func axValue(_ value: CFTypeRef?, _ type: AXValueType) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        // ADR 0005 D44
        let axValue = unsafeDowncast(value, to: AXValue.self)
        return AXValueGetType(axValue) == type ? axValue : nil
    }

    static func caret(_ element: AXUIElement) -> Int? {
        selectedRange(element)?.lowerBound
    }

    static func selectedRange(_ element: AXUIElement) -> Range<Int>? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute),
            CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        // ADR 0005 D44
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange, AXValueGetValue(axValue, .cfRange, &range),
            range.length >= 0
        else { return nil }
        return range.location..<(range.location + range.length)
    }
}
