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
    /// The field's frame in Accessibility coordinates (the top left of the primary display,
    /// y down), when it reports one.
    public let frame: CGRect?
    /// The element, nil for a test's field.
    let element: AXUIElement?

    /// The smallest box a take lands in by itself, in points: a page can hide a box that size
    /// or smaller under the pointer, and no one dictates into a box they cannot see.
    public static let smallest = CGSize(width: 24, height: 12)

    /// Whether a take may land here without a click: a box with a frame at least `smallest`.
    public var isLandable: Bool {
        guard let frame else { return element == nil }
        return frame.width >= Self.smallest.width && frame.height >= Self.smallest.height
    }

    /// A field with no element behind it, for tests.
    public init(pid: pid_t, print: BoxPrint, isSecure: Bool = false, frame: CGRect? = nil) {
        self.init(pid: pid, print: print, isSecure: isSecure, frame: frame, element: nil)
    }

    init(pid: pid_t, print: BoxPrint, isSecure: Bool, frame: CGRect?, element: AXUIElement?) {
        self.pid = pid
        self.print = print
        self.isSecure = isSecure
        self.frame = frame
        self.element = element
    }

}

/// Finds a text field for a take when nothing has focus, and moves the focus to it; the real
/// finder asks the Accessibility API.
public protocol LandingFinding: Sendable {
    /// The text field at `point`, in Accessibility coordinates, in the app `pid`, or nil.
    func field(at point: CGPoint, in pid: pid_t) -> LandingField?
    /// The one text field in the front window of `pid` that matches a print, trying `prints` in
    /// order; nil when none matches, or when two fields match the same print.
    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField?
    /// The print of the focused element, for remembering where a paste went.
    func focusedPrint() -> BoxPrint?
    /// The host of the page in the front window of a browser `pid`, nil when none.
    func site(in pid: pid_t) -> String?
    /// Asks the field's app to focus it; true when the app took the request. Whether the focus
    /// moved is read afterwards, as for any paste.
    func focus(_ field: LandingField) -> Bool
    /// Whether a click at `point` (Accessibility coordinates) put the focus in the text field
    /// there with nothing selected: a carried take drops only then, never into a field that kept
    /// its focus from before, and never over a selection the click or a drag made.
    func clickFocusedField(at point: CGPoint) -> Bool
}

/// `LandingFinding` over the Accessibility API, every query with the focus reader's 0.2 s
/// messaging timeout. The walk of a window is bounded in depth, size and time, so a huge web
/// page costs at most `walkBudget`.
public struct AccessibilityLandingFinder: LandingFinding {
    /// How far up from the element under the pointer a text field is looked for: a web view's
    /// hit test lands on a paragraph inside the editor.
    static let parentSteps = 8
    static let walkDepth = 40
    static let walkLimit = 3000
    static let walkBudget: TimeInterval = 0.15
    static let walkTimeout: Float = 0.05
    static let editableAncestor = "AXEditableAncestor"

    public init() {}

    /// The text field at `point`, in Accessibility coordinates, in the app `pid`, or nil. The
    /// hit test is system wide, so it answers with what is visible there: a window of another
    /// app over the point finds nothing. Electron answers an app-level hit test with its menu
    /// bar, so the app's own element cannot be asked.
    public func field(at point: CGPoint, in pid: pid_t) -> LandingField? {
        guard var element = Self.element(at: point), Self.owner(of: element) == pid else {
            return nil
        }
        for _ in 0...Self.parentSteps {
            AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
            if let field = Self.field(element, pid: pid) { return field.isLandable ? field : nil }
            guard let parent = AccessibilityFocusReader.element(element, kAXParentAttribute)
            else { return nil }
            element = parent
        }
        return nil
    }

    public func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? {
        guard !prints.isEmpty else { return nil }
        let fields = textFields(inFrontWindowOf: pid)
        for print in prints {
            let matching = fields.filter { $0.print.matches(print) }
            if matching.count == 1 { return matching[0] }
        }
        return nil
    }

    public func focusedPrint() -> BoxPrint? {
        guard let element = AccessibilityFocusReader.focusedUIElement() else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        return Self.field(element, pid: pid).map(\.print)
    }

    public func clickFocusedField(at point: CGPoint) -> Bool {
        guard let element = Self.element(at: point), let owner = Self.owner(of: element),
            let focused = AccessibilityFocusReader.element(
                Self.application(owner), kAXFocusedUIElementAttribute),
            let field = Self.field(focused, pid: owner), !field.isSecure,
            Self.click(at: point, hit: element, isOn: focused, frame: field.frame)
        else { return false }
        guard
            let range = AccessibilityFocusReader.attribute(focused, kAXSelectedTextRangeAttribute),
            CFGetTypeID(range) == AXValueGetTypeID()
        else { return true }
        var selection = CFRange()
        // The type id check above is the invariant the downcast relies on.
        AXValueGetValue(unsafeDowncast(range, to: AXValue.self), .cfRange, &selection)
        return selection.length == 0
    }

    /// Whether a click at `point` that hit `hit` was on the focused field: inside its frame, or
    /// on an element within it. The frame comes first: T3 Code's composer hit tests to an
    /// element outside its text area below the first line (2026-11-02).
    static func click(
        at point: CGPoint, hit: AXUIElement, isOn focused: AXUIElement, frame: CGRect?
    ) -> Bool {
        if let frame, frame.contains(point) { return true }
        var element = hit
        for _ in 0...parentSteps {
            if CFEqual(element, focused) { return true }
            guard let parent = AccessibilityFocusReader.element(element, kAXParentAttribute)
            else { return false }
            element = parent
        }
        return false
    }

    public func focus(_ field: LandingField) -> Bool {
        guard let element = field.element else { return false }
        return AXUIElementSetAttributeValue(
            element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            == .success
    }

    /// The visible element at `point`, in Accessibility coordinates, whichever app owns it.
    /// Never at a point one of this process's own windows covers, off the main thread: the
    /// system answers that hit test in this process, on the calling thread, and the window's
    /// SwiftUI accessibility traps there. The app checks first (`OwnWindows`).
    public static func element(at point: CGPoint) -> AXUIElement? {
        var hit: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(
                AccessibilityFocusReader.systemWide(), Float(point.x), Float(point.y), &hit)
                == .success
        else { return nil }
        return hit
    }

    /// The text box at `point` (Accessibility coordinates) in whichever app shows it there,
    /// other than `excluding`, and its frame in AppKit screen coordinates: what a carried
    /// take's ring is drawn around. Nil for no box, a password box, or one with no frame.
    public func ringFrame(at point: CGPoint, excluding: pid_t) -> CGRect? {
        guard let element = Self.element(at: point), let owner = Self.owner(of: element),
            owner != excluding, let field = field(at: point, in: owner), !field.isSecure,
            let frame = field.frame
        else { return nil }
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return FocusedElement.appKitRect(fromAccessibility: frame, primaryHeight: primaryHeight)
    }

    /// The host of the page in the front window of `pid`, for a browser: what boxes are
    /// remembered by there, since one browser shows every site. Nil when it reports none.
    public func site(in pid: pid_t) -> String? {
        guard let window = Self.frontWindow(of: pid) else { return nil }
        var level = [window]
        for _ in 0..<12 {
            var next: [AXUIElement] = []
            for element in level {
                AXUIElementSetMessagingTimeout(element, Self.walkTimeout)
                if AccessibilityFocusReader.string(element, kAXRoleAttribute)
                    == FocusedElement.webAreaRole
                {
                    let url = AccessibilityFocusReader.attribute(element, kAXURLAttribute)
                    let host =
                        (url as? URL)?.host()
                        ?? (url as? String).flatMap { URL(string: $0)?.host() }
                    if let host, !host.isEmpty { return host }
                    continue
                }
                if let children = AccessibilityFocusReader.attribute(element, kAXChildrenAttribute)
                    as? [AXUIElement]
                {
                    next.append(contentsOf: children)
                }
            }
            guard !next.isEmpty else { break }
            level = next
        }
        return nil
    }

    /// The process that owns `element`.
    public static func owner(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    /// Every text field in the front window of `pid`, within the walk's bounds.
    func textFields(inFrontWindowOf pid: pid_t) -> [LandingField] {
        guard let window = Self.frontWindow(of: pid) else { return [] }
        return Self.textFields(in: window, pid: pid)
    }

    /// The app's focused window, or its main window, or its first window: an app in front
    /// has a focused one, an app behind may only have the others.
    static func frontWindow(of pid: pid_t) -> AXUIElement? {
        let app = application(pid)
        if let window = AccessibilityFocusReader.element(app, kAXFocusedWindowAttribute) {
            return window
        }
        if let window = AccessibilityFocusReader.element(app, kAXMainWindowAttribute) {
            return window
        }
        // An app's windows can start with a helper (a web view's), so a standard window first.
        let windows = AccessibilityFocusReader.attribute(app, kAXWindowsAttribute) as? [AXUIElement]
        return windows?.first {
            AccessibilityFocusReader.string($0, kAXSubroleAttribute) == kAXStandardWindowSubrole
        } ?? windows?.first
    }

    /// The app's element, its messaging timeout set.
    static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AccessibilityFocusReader.messagingTimeout)
        return app
    }

    /// The element as a landing field, when it is an enabled text control of `pid`.
    static func field(_ element: AXUIElement, pid: pid_t) -> LandingField? {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
            let role = AccessibilityFocusReader.string(element, kAXRoleAttribute),
            FocusedElement.textRoles.contains(role),
            AccessibilityFocusReader.attribute(element, kAXEnabledAttribute) as? Bool != false
        else { return nil }
        let subrole = AccessibilityFocusReader.string(element, kAXSubroleAttribute)
        let classes = AccessibilityFocusReader.attribute(element, "AXDOMClassList") as? [String]
        // A web view's dropdowns are combo boxes too, with a settable value; Chromium marks an
        // element that takes typed text with an editable ancestor (itself), so only that one
        // counts. A native combo box counts when its value takes text.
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

    /// Every text field in `window`, breadth first, within the walk's bounds. A web page is
    /// not walked: it is asked for its text fields in one call, the search VoiceOver's rotor
    /// uses, which answers in a millisecond where Gmail's 3,400 elements took seconds to
    /// walk. A page that cannot answer is walked like the rest.
    static func textFields(in window: AXUIElement, pid: pid_t) -> [LandingField] {
        let deadline = Date().addingTimeInterval(walkBudget)
        var fields: [LandingField] = []
        var level = [window]
        var visited = 0
        for _ in 0..<walkDepth {
            var next: [AXUIElement] = []
            for element in level {
                visited += 1
                guard visited <= walkLimit, Date() < deadline else { return fields }
                // A shorter timeout than the focus reader's: one stalled element costs the walk
                // little, and the budget is checked again at the next.
                AXUIElementSetMessagingTimeout(element, Self.walkTimeout)
                let role = AccessibilityFocusReader.string(element, kAXRoleAttribute)
                if role == FocusedElement.webAreaRole, let found = searchTextFields(in: element) {
                    // The page's own boxes only: a frame embedded from another site (an ad, a
                    // widget) is a page of its own, and its boxes are not this site's.
                    fields += found.filter { isInPage(element, $0) }
                        .compactMap { field($0, pid: pid) }.filter(\.isLandable)
                    continue
                }
                if let role, FocusedElement.textRoles.contains(role),
                    let field = field(element, pid: pid)
                {
                    if field.isLandable { fields.append(field) }
                    continue
                }
                if let children = AccessibilityFocusReader.attribute(
                    element, kAXChildrenAttribute) as? [AXUIElement]
                {
                    next.append(contentsOf: children)
                }
            }
            guard !next.isEmpty else { break }
            level = next
        }
        return fields
    }

    /// Whether `element`'s nearest page is `page` itself, not a frame embedded in it.
    static func isInPage(_ page: AXUIElement, _ element: AXUIElement) -> Bool {
        var current = element
        for _ in 0..<64 {
            guard let parent = AccessibilityFocusReader.element(current, kAXParentAttribute) else {
                return false
            }
            if AccessibilityFocusReader.string(parent, kAXRoleAttribute)
                == FocusedElement.webAreaRole
            {
                return CFEqual(parent, page)
            }
            current = parent
        }
        return false
    }

    /// The text fields of a web page, from its own search; nil when the page cannot search.
    static func searchTextFields(in webArea: AXUIElement) -> [AXUIElement]? {
        let predicate: [String: Any] = [
            "AXSearchKey": "AXTextFieldSearchKey", "AXResultsLimit": 200,
            "AXDirection": "AXDirectionNext", "AXImmediateDescendantsOnly": false,
            // Only what can be seen: a hidden box never takes a take.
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
