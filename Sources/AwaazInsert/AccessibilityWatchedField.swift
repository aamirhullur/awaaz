import ApplicationServices
import AwaazCore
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
        guard let pid = AccessibilityLandingFinder.owner(of: element) else { return nil }
        AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
        self.element = element
        self.pid = pid
    }

    func isSame(as other: any WatchableField) -> Bool {
        guard let other = other as? AccessibilityWatchedField else { return false }
        return other.pid == pid && CFEqual(other.element, element)
    }

    func characterCount() throws(FieldReadError) -> Int {
        if let count = try read(kAXNumberOfCharactersAttribute, as: Int.self) { return count }
        // ADR 0005 D55
        return try value().utf16.count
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
        guard let text = try read(kAXValueAttribute, as: String.self) else { throw .failed }
        return text
    }

    private func read<T>(_ name: String, as type: T.Type) throws(FieldReadError) -> T? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        if result == .success, let value = value as? T { return value }
        try check(result)
        return nil
    }

    func selection() -> Range<Int>? {
        AccessibilityFocusReader.selectedRange(element).flatMap { $0.lowerBound >= 0 ? $0 : nil }
    }

    func isSecure() -> Bool {
        AccessibilityFocusReader.string(element, kAXSubroleAttribute) == kAXSecureTextFieldSubrole
    }

    func isComposing() -> Bool {
        let marked = AccessibilityFocusReader.attribute(element, Self.markedRange)
        if let range = AccessibilityFocusReader.unpack(marked, .cfRange, CFRange()),
            range.length > 0
        {
            return true
        }
        return AccessibilityFocusReader.attribute(element, Self.markedMarkerRange) != nil
    }

    func isFocused() -> Bool {
        guard let app = AccessibilityStart.app(pid),
            let focused = AccessibilityFocusReader.element(app, kAXFocusedUIElementAttribute)
        else { return false }
        return CFEqual(focused, element)
    }

    func classNames() -> [String] {
        AccessibilityFocusReader.lineage(of: element, upTo: Self.ancestorDepth + 1).flatMap {
            AccessibilityFocusReader.attribute($0, Self.classList) as? [String] ?? []
        }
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
}
