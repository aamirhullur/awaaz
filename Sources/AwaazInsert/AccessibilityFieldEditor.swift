import AppKit
import ApplicationServices

/// `FieldEditing` over NSWorkspace and AXUIElement, every query with the focus reader's 0.2 s
/// messaging timeout. Each call looks the focused element up afresh.
public struct AccessibilityFieldEditor: FieldEditing {
    public init() {}

    public func frontmostBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    public func focusedField() -> EditableField? {
        guard let element = AccessibilityFocusReader.focusedUIElement(),
            let focused = AccessibilityFocusReader.describe(element)
        else { return nil }
        return EditableField(
            isEditable: focused.isEditable,
            isSecure: focused.isSecure,
            isSelectedTextSettable: focused.isSelectedTextSettable,
            // A password field's value is the secret itself: never read.
            value: focused.isSecure
                ? nil : AccessibilityFocusReader.string(element, kAXValueAttribute))
    }

    public func select(_ range: Range<Int>) -> Bool {
        guard let element = AccessibilityFocusReader.focusedUIElement() else { return false }
        var selection = CFRange(location: range.lowerBound, length: range.count)
        guard let value = AXValueCreate(.cfRange, &selection) else { return false }
        return AXUIElementSetAttributeValue(
            element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    public func replaceSelection(with text: String) -> Bool {
        guard let element = AccessibilityFocusReader.focusedUIElement() else { return false }
        return AXUIElementSetAttributeValue(
            element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }
}
