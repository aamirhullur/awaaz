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

    /// Bounds on the walk of a window for its text, so a huge web page or a terminal's long
    /// scrollback costs at most `walkBudget`.
    static let walkDepth = 60
    static let walkLimit = 4000
    static let walkBudget: TimeInterval = 0.25
    static let walkTimeout: Float = 0.05
    /// The most characters one element gives, the end of it kept: a terminal's scrollback is one
    /// text area, and its latest lines are what is on screen.
    static let elementLimit = 20000
    /// The roles whose value is text the person reads.
    static let textRoles: Set<String> = [kAXStaticTextRole, kAXTextAreaRole, kAXTextFieldRole]

    /// The text of the front window of `pid`, walked depth first in reading order. Texts with the
    /// same parent, such as the runs of one paragraph split by a link, are joined by a space,
    /// others by a line break. Never this app's own windows: the system answers that walk inside
    /// this process, on the calling thread (2026-10-28, the hit test crash).
    public func windowText(pid: pid_t) -> String {
        guard pid != getpid() else { return "" }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        guard let window = Self.element(app, kAXFocusedWindowAttribute) else { return "" }
        let deadline = Date.now.addingTimeInterval(Self.walkBudget)
        var stack: [(element: AXUIElement, depth: Int, parent: Int)] = [(window, 0, -1)]
        var visited = 0
        var lastParent = -2
        var text = ""
        let names =
            [kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute, kAXChildrenAttribute]
            as CFArray
        while let (element, depth, parent) = stack.popLast(), visited < Self.walkLimit,
            Date.now < deadline
        {
            visited += 1
            AXUIElementSetMessagingTimeout(element, Self.walkTimeout)
            var values: CFArray?
            guard
                AXUIElementCopyMultipleAttributeValues(element, names, [], &values) == .success,
                let values = values as? [AnyObject], values.count == 4
            else { continue }
            let role = values[0] as? String
            if let role, Self.textRoles.contains(role),
                values[1] as? String != kAXSecureTextFieldSubrole,
                let value = values[2] as? String,
                !value.isEmpty
            {
                if !text.isEmpty { text += parent == lastParent ? " " : "\n" }
                text +=
                    value.count > Self.elementLimit
                    ? String(value.suffix(Self.elementLimit)) : value
                lastParent = parent
            }
            guard depth < Self.walkDepth, let children = values[3] as? [AXUIElement] else {
                continue
            }
            // Reversed onto the stack, so the first child is walked first.
            for child in children.reversed() {
                stack.append((child, depth + 1, visited))
            }
        }
        return text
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
