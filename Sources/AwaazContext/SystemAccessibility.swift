import AppKit
import ApplicationServices

/// `AccessibilityReading` over NSWorkspace and AXUIElement, every query with a 0.2 s
/// messaging timeout so a stalled app cannot block the take.
public struct SystemAccessibility: AccessibilityReading {
    static let messagingTimeout: Float = 0.2

    public init() {}

    public func frontmostApp() -> FrontmostApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return FrontmostApp(
            bundleID: app.bundleIdentifier, name: app.localizedName, pid: app.processIdentifier)
    }

    public func windowTitle(pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        guard let window = Self.element(app, kAXFocusedWindowAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(window, Self.messagingTimeout)
        return Self.string(window, kAXTitleAttribute)
    }

    public func focusedText() -> FocusedText {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, Self.messagingTimeout)
        guard let element = Self.element(system, kAXFocusedUIElementAttribute) else {
            return FocusedText()
        }
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
        // Checked here too, for when the focus reader could not say: a secure field's text is
        // the secret itself.
        guard Self.string(element, kAXSubroleAttribute) != kAXSecureTextFieldSubrole else {
            return FocusedText()
        }
        return FocusedText(
            selection: Self.string(element, kAXSelectedTextAttribute),
            value: Self.string(element, kAXValueAttribute))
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
}
