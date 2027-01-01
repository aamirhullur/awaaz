import ApplicationServices
import AwaazCore
import os

// ADR 0005 D213
/// Reads the focused element through the Accessibility API.
public struct AccessibilityFocusReader: FocusReading {
    static let messagingTimeout: Float = 0.2
    static let manualAccessibility = "AXManualAccessibility"
    // ADR 0005 D259
    static let selectedMarkerRange = "AXSelectedTextMarkerRange"
    static let boundsForMarkerRange = "AXBoundsForTextMarkerRange"
    // ADR 0005 D259
    static let chromiumNode = "ChromeAXNodeId"

    private let seen = SeenProcesses()

    public init() {}

    public func snapshot(locatingCaret: Bool) -> FocusSnapshot? {
        guard let app = AccessibilityStart.focusedApp() else { return nil }
        enableTreeIfFirstSeen(app)
        return Self.focusedUIElement(in: app).flatMap {
            Self.describe($0, locatingCaret: locatingCaret)?.snapshot
        }
    }

    public func surroundings() -> CaretSurroundings? {
        focusedField().flatMap(CaretSurroundings.read(from:))
    }

    public func classNames() -> [String]? {
        focusedField()?.classNames()
    }

    private func focusedField() -> AccessibilityWatchedField? {
        Self.focusedUIElement().flatMap(AccessibilityWatchedField.init)
    }

    // ADR 0005 D255
    static func focusedUIElement() -> AXUIElement? {
        AccessibilityStart.focusedApp().flatMap(focusedUIElement(in:))
    }

    static func focusedUIElement(in app: AXUIElement) -> AXUIElement? {
        guard let element = Self.element(app, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    // ADR 0005 D43
    static func describe(_ element: AXUIElement, locatingCaret: Bool) -> FocusedElement? {
        guard let pid = AccessibilityLandingFinder.owner(of: element) else { return nil }
        let value: FocusedElement.Value =
            switch Self.attribute(element, kAXValueAttribute) {
            case nil: .none
            case is String: .text
            default: .other
            }
        let (caret, caretBounds) =
            locatingCaret
            ? Self.locatedCaret(element) : (Self.selectedRange(element)?.lowerBound, nil)
        return FocusedElement(
            pid: pid,
            role: Self.string(element, kAXRoleAttribute),
            subrole: Self.string(element, kAXSubroleAttribute),
            value: value,
            isValueSettable: Self.isSettable(element, kAXValueAttribute),
            isSelectedTextSettable: Self.isSettable(element, kAXSelectedTextAttribute),
            caret: caret,
            frame: Self.frame(element).map { FocusedElement.appKitRect(fromAccessibility: $0) },
            caretFrame: caretBounds.map { FocusedElement.appKitRect(fromAccessibility: $0) })
    }

    private func enableTreeIfFirstSeen(_ app: AXUIElement) {
        guard let pid = AccessibilityLandingFinder.owner(of: app), seen.firstSighting(of: pid)
        else { return }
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

    static func lineage(of element: AXUIElement, upTo count: Int) -> some Sequence<AXUIElement> {
        sequence(first: element) { child in
            let parent = Self.element(child, kAXParentAttribute)
            if let parent { AXUIElementSetMessagingTimeout(parent, messagingTimeout) }
            return parent
        }.prefix(count)
    }

    static func page(containing element: AXUIElement) -> AXUIElement? {
        lineage(of: element, upTo: 65).dropFirst().first {
            string($0, kAXRoleAttribute) == FocusedElement.webAreaRole
        }
    }

    static func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return result == .success && settable.boolValue
    }

    // ADR 0005 D45
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard
            let origin = unpack(attribute(element, kAXPositionAttribute), .cgPoint, CGPoint.zero),
            let size = unpack(attribute(element, kAXSizeAttribute), .cgSize, CGSize.zero)
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    // ADR 0005 D259
    enum MarkerBounds: Equatable {
        case found(CGRect)
        case nothing
        case noAnswer
    }

    // ADR 0005 D259
    static func locatedCaret(_ element: AXUIElement) -> (caret: Int?, bounds: CGRect?) {
        let (selection, marker) = selectionAndMarker(element)
        guard let selection else { return (nil, nil) }
        let bounds = caretBounds(
            isSelectionEmpty: selection.isEmpty,
            byMarker: { marker.map { Self.bounds(element, atMarker: $0) } ?? .nothing },
            byOffset: { Self.bounds(element, at: selection.lowerBound) },
            isOnScreen: Self.isOnScreen)
        return (selection.lowerBound, bounds)
    }

    // ADR 0005 D259
    static func caretBounds(
        isSelectionEmpty: Bool, byMarker: () -> MarkerBounds, byOffset: () -> CGRect?,
        isOnScreen: (CGPoint) -> Bool
    ) -> CGRect? {
        guard isSelectionEmpty else { return byOffset() }
        switch byMarker() {
        case .found(let rect)
        where !rect.isNull && rect.width > 0 && rect.width < rect.height
            && isOnScreen(CGPoint(x: rect.midX, y: rect.midY)):
            return rect
        case .found, .nothing: return byOffset()
        case .noAnswer: return nil
        }
    }

    private static func isOnScreen(_ point: CGPoint) -> Bool {
        var count: UInt32 = 0
        return CGGetDisplaysWithPoint(point, 0, nil, &count) == .success && count > 0
    }

    // ADR 0005 D259
    static func selectionAndMarker(
        _ element: AXUIElement
    ) -> (selection: Range<Int>?, marker: CFTypeRef?) {
        let names = [kAXSelectedTextRangeAttribute, selectedMarkerRange, chromiumNode] as CFArray
        var answers: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(element, names, [], &answers)
        guard result != .cannotComplete else { return (nil, nil) }
        guard result == .success, let values = answers as? [AnyObject], values.count == 3 else {
            return (selectedRange(element), nil)
        }
        let isChromium = CFGetTypeID(values[2]) != AXValueGetTypeID()
        let hasMarker = CFGetTypeID(values[1]) == AXTextMarkerRangeGetTypeID()
        return (range(from: values[0]), hasMarker && !isChromium ? values[1] : nil)
    }

    // ADR 0005 D46
    static func bounds(_ element: AXUIElement, at caret: Int) -> CGRect? {
        var range = CFRange(location: caret, length: 0)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        guard
            case .found(let rect) = bounds(
                element, kAXBoundsForRangeParameterizedAttribute, parameter)
        else { return nil }
        return rect
    }

    // ADR 0005 D259
    static func bounds(_ element: AXUIElement, atMarker marker: CFTypeRef) -> MarkerBounds {
        bounds(element, boundsForMarkerRange, marker)
    }

    private static func bounds(
        _ element: AXUIElement, _ name: String, _ parameter: CFTypeRef
    ) -> MarkerBounds {
        var value: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element, name as CFString, parameter, &value)
        if result == .cannotComplete { return .noAnswer }
        guard result == .success, let rect = unpack(value, .cgRect, CGRect.zero) else {
            return .nothing
        }
        return .found(rect)
    }

    static func unpack<T>(_ value: CFTypeRef?, _ type: AXValueType, _ empty: T) -> T? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        // ADR 0005 D44
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var unpacked = empty
        let isUnpacked = withUnsafeMutablePointer(to: &unpacked) {
            AXValueGetValue(axValue, type, $0)
        }
        return isUnpacked ? unpacked : nil
    }

    static func selectedRange(_ element: AXUIElement) -> Range<Int>? {
        range(from: attribute(element, kAXSelectedTextRangeAttribute))
    }

    private static func range(from value: CFTypeRef?) -> Range<Int>? {
        guard let range = unpack(value, .cfRange, CFRange()), range.length >= 0 else { return nil }
        return range.location..<(range.location + range.length)
    }
}
