import AppKit
import ApplicationServices

// ADR 0005 D212
/// FieldEditing over NSWorkspace and AXUIElement.
public struct AccessibilityFieldEditor: FieldEditing {
    public init() {}

    public func frontmostBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    public func focusedField() -> EditableField? {
        guard let element = AccessibilityFocusReader.focusedUIElement(),
            let focused = AccessibilityFocusReader.describe(element, locatingCaret: false)
        else { return nil }
        return EditableField(
            isEditable: focused.isEditable,
            isSecure: focused.isSecure,
            isSelectedTextSettable: focused.isSelectedTextSettable,
            // ADR 0005 D42
            value: focused.isSecure
                ? nil : AccessibilityFocusReader.string(element, kAXValueAttribute),
            isWebContent: focused.role == FocusedElement.webAreaRole
                || AccessibilityFocusReader.page(containing: element) != nil,
            element: FieldElement(element),
            selection: AccessibilityFocusReader.selectedRange(element))
    }

    public func select(_ range: Range<Int>, in field: FieldElement) -> Bool {
        var selection = CFRange(location: range.lowerBound, length: range.count)
        guard let value = AXValueCreate(.cfRange, &selection) else { return false }
        return AXUIElementSetAttributeValue(
            field.element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    // ADR 0005 D253
    public func selections(of field: FieldElement) -> AsyncStream<Range<Int>?> {
        let (selections, changed) = AsyncStream<Range<Int>?>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        let changes = ElementChanges.stream(
            of: field.element, posting: [kAXSelectedTextChangedNotification])
        let reader = Task {
            changed.yield(await Self.selection(of: field))
            for await _ in changes {
                changed.yield(await Self.selection(of: field))
            }
            changed.finish()
        }
        changed.onTermination = { _ in reader.cancel() }
        return selections
    }

    private static func selection(of field: FieldElement) async -> Range<Int>? {
        await AccessibilityRequests.ask(field.pid) {
            AccessibilityFocusReader.selectedRange(field.element)
        }
    }

    public func replaceSelection(with text: String, in field: FieldElement) -> Bool {
        AXUIElementSetAttributeValue(
            field.element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }
}
