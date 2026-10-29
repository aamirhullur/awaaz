import ApplicationServices
import AwaazCore
import os

/// Reads the focused element through the Accessibility API. Every query carries a 0.2 s
/// messaging timeout so a stalled app cannot block the take. The first time a process is
/// seen its AXManualAccessibility attribute is set, which switches on the tree in Electron and
/// Chromium apps; other apps ignore the attribute.
public struct AccessibilityFocusReader: FocusReading {
    static let messagingTimeout: Float = 0.2
    static let manualAccessibility = "AXManualAccessibility"

    private let seen = SeenProcesses()

    public init() {}

    public func snapshot() -> FocusSnapshot? {
        focusedElement()?.snapshot
    }

    public func surroundings() -> CaretSurroundings? {
        Self.focusedUIElement().flatMap(AccessibilityWatchedField.init).flatMap(
            CaretSurroundings.read(from:))
    }

    func focusedElement() -> FocusedElement? {
        let system = Self.systemWide()
        enableTreeIfFirstSeen(system)
        return Self.focusedUIElement(system).flatMap(Self.describe)
    }

    /// The element with keyboard focus, its messaging timeout set.
    static func focusedUIElement(_ system: AXUIElement = systemWide()) -> AXUIElement? {
        guard let element = Self.element(system, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    /// The system-wide element with the messaging timeout set.
    static func systemWide() -> AXUIElement {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        return system
    }

    /// What `element` reports about itself, before any judgement.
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

    private func enableTreeIfFirstSeen(_ system: AXUIElement) {
        guard let app = Self.element(system, kAXFocusedApplicationAttribute) else { return }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success, seen.firstSighting(of: pid) else {
            return
        }
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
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
        // The type id check above is the invariant the downcast relies on.
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    static func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return result == .success && settable.boolValue
    }

    /// The element's position and size, in Accessibility coordinates.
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

    /// The bounds of the empty range at `caret`, in Accessibility coordinates. Many text views
    /// answer with the insertion point's rectangle; the rest fail and the frame stands in.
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

    /// The value as an AXValue holding `type`, or nil.
    private static func axValue(_ value: CFTypeRef?, _ type: AXValueType) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        // The type id check above is the invariant the downcast relies on.
        let axValue = unsafeDowncast(value, to: AXValue.self)
        return AXValueGetType(axValue) == type ? axValue : nil
    }

    static func caret(_ element: AXUIElement) -> Int? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute),
            CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        // The type id check above is the invariant the downcast relies on.
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange, AXValueGetValue(axValue, .cfRange, &range)
        else { return nil }
        return range.location
    }
}
