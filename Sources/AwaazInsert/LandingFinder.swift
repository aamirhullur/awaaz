import ApplicationServices
import AwaazCore
import Foundation

/// A text field a take could land in when nothing has focus: where it is and what it is.
public struct LandingField: @unchecked Sendable {
    /// The process that owns the field.
    public let pid: pid_t
    /// What the field is remembered by.
    public let print: BoxPrint
    /// Whether the field hides its contents, such as a password field.
    public let isSecure: Bool
    /// The field's frame in Accessibility coordinates (the top left of the primary display, y down), when it reports one.
    public let frame: CGRect?
    let element: AXUIElement?

    // ADR 0005 D241
    /// The smallest box a take lands in by itself, in points.
    public static let smallest = CGSize(width: 24, height: 12)

    /// Whether a take may land here without a click: a box with a frame at least `smallest`.
    public var isLandable: Bool {
        guard let frame else { return element == nil }
        return frame.width >= Self.smallest.width && frame.height >= Self.smallest.height
    }

    // ADR 0005 D123
    /// A field, and the element it was read from; tests have none.
    public init(
        pid: pid_t, print: BoxPrint, isSecure: Bool = false, frame: CGRect? = nil,
        element: AXUIElement? = nil
    ) {
        self.pid = pid
        self.print = print
        self.isSecure = isSecure
        self.frame = frame
        self.element = element
    }
}

/// Finds a text field for a take when nothing has focus, and moves the focus to it.
public protocol LandingFinding: Sendable {
    /// The text field at `point`, in Accessibility coordinates, in the app `pid`, or nil.
    func field(at point: CGPoint, in pid: pid_t) -> LandingField?
    /// The one text field in the front window of pid most like a print, trying prints in order; nil when none or a tie.
    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField?
    /// The print of the focused element, for remembering where a paste went.
    func focusedPrint() -> BoxPrint?
    /// The host of the page in the front window of a browser `pid`, nil when none.
    func site(in pid: pid_t) -> String?
    // ADR 0005 D240
    /// Asks the field's app to focus it; true when the app took the request.
    func focus(_ field: LandingField) -> Bool
    /// Each change of the focused element in the app pid from now until the stream is dropped; it ends at once when the app cannot be watched.
    func focusChanges(in pid: pid_t) -> AsyncStream<Void>
    // ADR 0005 D239
    /// Whether a click at point (Accessibility coordinates) put the focus in the text field there with nothing selected.
    func clickFocusedField(at point: CGPoint) -> Bool
}

// ADR 0005 D238
/// LandingFinding over the Accessibility API.
public struct AccessibilityLandingFinder: LandingFinding {
    // ADR 0005 D124
    static let parentSteps = 8
    static let walkDepth = 40
    static let walkLimit = 3000
    static let walkBudget: TimeInterval = 0.15
    static let walkTimeout: Float = 0.05
    static let editableAncestor = "AXEditableAncestor"

    public init() {}

    // ADR 0005 D237
    public func field(at point: CGPoint, in pid: pid_t) -> LandingField? {
        guard let element = Self.element(at: point), Self.owner(of: element) == pid else {
            return nil
        }
        AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
        for node in AccessibilityFocusReader.lineage(of: element, upTo: Self.parentSteps + 1) {
            if let field = Self.field(node, pid: pid) { return field.isLandable ? field : nil }
        }
        return nil
    }

    public func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? {
        guard !prints.isEmpty else { return nil }
        let fields = Self.frontWindow(of: pid).map { Self.textFields(in: $0, pid: pid) } ?? []
        let found = fields.map(\.print)
        return prints.lazy.compactMap { $0.closest(in: found) }.first.map { fields[$0] }
    }

    public func focusedPrint() -> BoxPrint? {
        guard let element = AccessibilityFocusReader.focusedUIElement(),
            let pid = Self.owner(of: element)
        else { return nil }
        return Self.field(element, pid: pid)?.print
    }

    public func clickFocusedField(at point: CGPoint) -> Bool {
        guard let element = Self.element(at: point), let owner = Self.owner(of: element),
            let app = AccessibilityStart.app(owner),
            let focused = AccessibilityFocusReader.element(app, kAXFocusedUIElementAttribute),
            let field = Self.field(focused, pid: owner), !field.isSecure,
            Self.click(at: point, hit: element, isOn: focused, frame: field.frame)
        else { return false }
        let range = AccessibilityFocusReader.attribute(focused, kAXSelectedTextRangeAttribute)
        return (AccessibilityFocusReader.unpack(range, .cfRange, CFRange())?.length ?? 0) == 0
    }

    // ADR 0005 D125
    static func click(
        at point: CGPoint, hit: AXUIElement, isOn focused: AXUIElement, frame: CGRect?
    ) -> Bool {
        if let frame, frame.contains(point) { return true }
        let lineage = sequence(first: hit) {
            AccessibilityFocusReader.element($0, kAXParentAttribute)
        }
        return lineage.prefix(parentSteps + 1).contains { CFEqual($0, focused) }
    }

    public func focus(_ field: LandingField) -> Bool {
        guard let element = field.element else { return false }
        return AXUIElementSetAttributeValue(
            element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            == .success
    }

    public func focusChanges(in pid: pid_t) -> AsyncStream<Void> {
        guard let app = AccessibilityStart.app(pid) else { return AsyncStream { $0.finish() } }
        return ElementChanges.stream(
            of: app, posting: [kAXFocusedUIElementChangedNotification])
    }

    // ADR 0005 D236
    /// The visible element at point, in Accessibility coordinates, whichever app owns it.
    public static func element(at point: CGPoint) -> AXUIElement? {
        AccessibilityStart.element(at: point)
    }

    // ADR 0005 D235
    /// The text box at point in whichever app shows it there, other than excluding, and its AppKit frame; nil for none or a password box.
    public func ringFrame(at point: CGPoint, excluding: pid_t) -> CGRect? {
        guard let element = Self.element(at: point), let owner = Self.owner(of: element),
            owner != excluding, let field = field(at: point, in: owner), !field.isSecure,
            let frame = field.frame
        else { return nil }
        return FocusedElement.appKitRect(fromAccessibility: frame)
    }

    // ADR 0005 D234
    public func site(in pid: pid_t) -> String? {
        guard let window = Self.frontWindow(of: pid) else { return nil }
        var site: String?
        Self.walk(window, levels: 12) { element in
            guard
                AccessibilityFocusReader.string(element, kAXRoleAttribute)
                    == FocusedElement.webAreaRole
            else { return .into }
            let url = AccessibilityFocusReader.attribute(element, kAXURLAttribute)
            let host = (url as? URL ?? (url as? String).flatMap { URL(string: $0) })?.host()
            guard let host, !host.isEmpty else { return .past }
            site = host
            return .stop
        }
        return site
    }

    private enum Step {
        case into, past, stop
    }

    private static func walk(
        _ window: AXUIElement, levels: Int, _ visit: (AXUIElement) -> Step
    ) {
        var level = [window]
        for _ in 0..<levels {
            var next: [AXUIElement] = []
            for element in level {
                // ADR 0005 D130
                AXUIElementSetMessagingTimeout(element, walkTimeout)
                switch visit(element) {
                case .into:
                    let children = AccessibilityFocusReader.attribute(
                        element, kAXChildrenAttribute)
                    next += children as? [AXUIElement] ?? []
                case .past: break
                case .stop: return
                }
            }
            level = next
        }
    }

    /// The process that owns `element`.
    public static func owner(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    // ADR 0005 D126
    static func frontWindow(of pid: pid_t) -> AXUIElement? {
        guard let app = AccessibilityStart.app(pid) else { return nil }
        if let window = AccessibilityFocusReader.element(app, kAXFocusedWindowAttribute)
            ?? AccessibilityFocusReader.element(app, kAXMainWindowAttribute)
        {
            return window
        }
        // ADR 0005 D127
        let windows = AccessibilityFocusReader.attribute(app, kAXWindowsAttribute) as? [AXUIElement]
        return windows?.first {
            AccessibilityFocusReader.string($0, kAXSubroleAttribute) == kAXStandardWindowSubrole
        } ?? windows?.first
    }

    static func field(_ element: AXUIElement, pid: pid_t) -> LandingField? {
        guard owner(of: element) == pid,
            let role = AccessibilityFocusReader.string(element, kAXRoleAttribute),
            FocusedElement.textRoles.contains(role),
            AccessibilityFocusReader.attribute(element, kAXEnabledAttribute) as? Bool != false
        else { return nil }
        let subrole = AccessibilityFocusReader.string(element, kAXSubroleAttribute)
        let classes =
            AccessibilityFocusReader.attribute(
                element, AccessibilityWatchedField.classList) as? [String]
        // ADR 0005 D128
        if role == kAXComboBoxRole {
            let typed =
                classes != nil
                ? AccessibilityFocusReader.attribute(element, Self.editableAncestor) != nil
                : AccessibilityFocusReader.isSettable(element, kAXValueAttribute)
            guard typed else { return nil }
        }
        let print = BoxPrint(
            role: role, subrole: subrole,
            placeholder: AccessibilityFocusReader.string(element, kAXPlaceholderValueAttribute),
            label: AccessibilityFocusReader.string(element, kAXDescriptionAttribute),
            domID: AccessibilityFocusReader.string(element, "AXDOMIdentifier"),
            domClasses: classes ?? [])
        return LandingField(
            pid: pid, print: print, isSecure: subrole == kAXSecureTextFieldSubrole,
            frame: AccessibilityFocusReader.frame(element), element: element)
    }

    // ADR 0005 D129
    static func textFields(in window: AXUIElement, pid: pid_t) -> [LandingField] {
        let deadline = Date().addingTimeInterval(walkBudget)
        var fields: [LandingField] = []
        var visited = 0
        walk(window, levels: walkDepth) { element in
            visited += 1
            guard visited <= walkLimit, Date() < deadline else { return .stop }
            let role = AccessibilityFocusReader.string(element, kAXRoleAttribute)
            if role == FocusedElement.webAreaRole, let found = searchTextFields(in: element) {
                // ADR 0005 D131
                fields += found.filter { isInPage(element, $0) }
                    .compactMap { field($0, pid: pid) }.filter(\.isLandable)
                return .past
            }
            guard let role, FocusedElement.textRoles.contains(role),
                let box = field(element, pid: pid)
            else { return .into }
            if box.isLandable { fields.append(box) }
            return .past
        }
        return fields
    }

    // ADR 0005 D132
    static func isInPage(_ page: AXUIElement, _ element: AXUIElement) -> Bool {
        AccessibilityFocusReader.page(containing: element).map { CFEqual($0, page) } ?? false
    }

    // ADR 0005 D133
    static func searchTextFields(in webArea: AXUIElement) -> [AXUIElement]? {
        let predicate: [String: Any] = [
            "AXSearchKey": "AXTextFieldSearchKey", "AXResultsLimit": 200,
            "AXDirection": "AXDirectionNext", "AXImmediateDescendantsOnly": false,
            // ADR 0005 D134
            "AXVisibleOnly": true,
        ]
        var result: CFTypeRef?
        AXUIElementSetMessagingTimeout(webArea, AccessibilityFocusReader.messagingTimeout)
        guard
            AXUIElementCopyParameterizedAttributeValue(
                webArea, "AXUIElementsForSearchPredicate" as CFString, predicate as CFDictionary,
                &result) == .success,
            let found = result as? [AXUIElement]
        else { return nil }
        for element in found {
            AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
        }
        return found
    }
}
