import ApplicationServices
import Darwin

/// `WatchableField` over one AXUIElement held from paste time, every query with the focus
/// reader's 0.2 s messaging timeout. It only reads: it never sets AXEnhancedUserInterface or any
/// other attribute.
final class AccessibilityWatchedField: WatchableField {
    /// The marked text range AppKit text views report while an input method composes.
    static let markedRange = "AXTextInputMarkedRange"
    /// WebKit's and Chromium's marked text, as a text marker range.
    static let markedMarkerRange = "AXTextInputMarkedTextMarkerRange"
    /// The class names Chromium reports for web content.
    static let classList = "AXDOMClassList"
    /// How many ancestors are checked for a terminal's or code editor's class names.
    static let ancestorDepth = 3

    let element: AXUIElement
    let pid: pid_t

    /// Holds `element`, setting its messaging timeout; nil when it reports no process.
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
        // Some elements report a value but no character count.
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
        // Without the ranged read, the value is cut down instead; it is under the length cap.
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

    /// Throws for a failure that says something: the element is gone, or the app did not answer.
    /// An unsupported attribute returns, so the caller can try another way.
    private func check(_ result: AXError) throws(FieldReadError) {
        switch result {
        case .invalidUIElement:
            throw .invalid
        case .cannotComplete:
            // The app is busy, or gone; a process that no longer exists is gone for good.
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
        // The type id check above is the invariant the downcast relies on.
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange, AXValueGetValue(axValue, .cfRange, &range)
        else { return nil }
        return range
    }
}
