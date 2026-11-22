import ApplicationServices
import Darwin

// ADR 0005 D50
final class AccessibilityWatchedField: WatchableField {
    // ADR 0005 D51
    static let markedRange = "AXTextInputMarkedRange"
    // ADR 0005 D52
    static let markedMarkerRange = "AXTextInputMarkedTextMarkerRange"
    // ADR 0005 D53
    static let classList = "AXDOMClassList"
    // ADR 0005 D54
    static let ancestorDepth = 3

    let element: AXUIElement
    let pid: pid_t

    init?(_ element: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
        self.element = element
        self.pid = pid
    }

    func isSame(as other: any WatchableField) -> Bool {
        guard let other = other as? AccessibilityWatchedField else { return false }
        return other.pid == pid && CFEqual(other.element, element)
    }

    func characterCount() throws(FieldReadError) -> Int {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            element, kAXNumberOfCharactersAttribute as CFString, &value)
        if result == .success, let count = value as? Int {
            return count
        }
        try check(result)
        // ADR 0005 D55
        return try self.value().utf16.count
    }

    func string(in range: Range<Int>) throws(FieldReadError) -> String {
        var cfRange = CFRange(location: range.lowerBound, length: range.count)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { throw .failed }
        var value: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value)
        if result == .success, let text = value as? String {
            return text
        }
        try check(result)
        // ADR 0005 D56
        let units = Array(try self.value().utf16)
        guard range.upperBound <= units.count else { throw .failed }
        return String(decoding: units[range], as: UTF16.self)
    }

    func value() throws(FieldReadError) -> String {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        if result == .success, let text = value as? String {
            return text
        }
        try check(result)
        throw .failed
    }

    func selection() -> Range<Int>? {
        guard let range = cfRange(kAXSelectedTextRangeAttribute), range.location >= 0,
            range.length >= 0
        else { return nil }
        return range.location..<(range.location + range.length)
    }

    func isSecure() -> Bool {
        AccessibilityFocusReader.string(element, kAXSubroleAttribute) == kAXSecureTextFieldSubrole
    }

    func isComposing() -> Bool {
        if let marked = cfRange(Self.markedRange), marked.length > 0 {
            return true
        }
        return AccessibilityFocusReader.attribute(element, Self.markedMarkerRange) != nil
    }

    func isFocused() -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AccessibilityFocusReader.messagingTimeout)
        guard let focused = AccessibilityFocusReader.element(app, kAXFocusedUIElementAttribute)
        else { return false }
        return CFEqual(focused, element)
    }

    func classNames() -> [String] {
        var names: [String] = []
        var current: AXUIElement? = element
        for _ in 0...Self.ancestorDepth {
            guard let node = current else { break }
            AXUIElementSetMessagingTimeout(node, AccessibilityFocusReader.messagingTimeout)
            if let list = AccessibilityFocusReader.attribute(node, Self.classList) as? [String] {
                names += list
            }
            current = AccessibilityFocusReader.element(node, kAXParentAttribute)
        }
        return names
    }

    // ADR 0005 D57
    private func check(_ result: AXError) throws(FieldReadError) {
        switch result {
        case .invalidUIElement:
            throw .invalid
        case .cannotComplete:
            // ADR 0005 D58
            throw kill(pid, 0) == 0 || errno == EPERM ? .failed : .invalid
        case .attributeUnsupported, .parameterizedAttributeUnsupported, .noValue, .success:
            return
        default:
            throw .failed
        }
    }

    private func cfRange(_ name: String) -> CFRange? {
        guard let value = AccessibilityFocusReader.attribute(element, name),
            CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        // ADR 0005 D44
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange, AXValueGetValue(axValue, .cfRange, &range)
        else { return nil }
        return range
    }
}
