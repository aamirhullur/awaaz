import ApplicationServices
import AwaazCore

/// What the Accessibility API reports about the focused element, before any judgement.
struct FocusedElement: Sendable, Equatable {
    /// The kind of thing the element's value attribute holds.
    enum Value: Sendable, Equatable {
        case none
        case text
        case other
    }

    var pid: pid_t
    var role: String?
    var subrole: String?
    var value: Value
    var isValueSettable: Bool
    var isSelectedTextSettable: Bool
    var caret: Int?
    /// The element's frame in AppKit screen coordinates.
    var frame: CGRect?
    /// The insertion point's bounds in AppKit screen coordinates.
    var caretFrame: CGRect?

    static let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
    /// Chromium and WebKit content, which has no public role constant.
    static let webAreaRole = "AXWebArea"

    /// Editable when the value is settable, the role is a text control, or a web area whose
    /// selection is settable (the contenteditable hint). A non-text value is never editable.
    var isEditable: Bool {
        guard value != .other else { return false }
        if isValueSettable { return true }
        guard let role else { return false }
        if Self.textRoles.contains(role) { return true }
        return role == Self.webAreaRole && isSelectedTextSettable
    }

    var isSecure: Bool {
        subrole == kAXSecureTextFieldSubrole
    }

    /// Converts a rectangle from Accessibility coordinates, whose origin is the top left of the
    /// primary display with y growing down, to AppKit screen coordinates, whose origin is its
    /// bottom left with y growing up. `primaryHeight` is the primary display's height in points.
    static func appKitRect(fromAccessibility rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    var snapshot: FocusSnapshot {
        FocusSnapshot(
            pid: pid, role: role ?? "", isEditable: isEditable, isSecure: isSecure, caret: caret,
            frame: frame, caretFrame: caretFrame)
    }
}
