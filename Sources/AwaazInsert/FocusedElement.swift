import ApplicationServices
import AwaazCore

// ADR 0005 D112
struct FocusedElement: Sendable, Equatable {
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
    // ADR 0005 D113
    var frame: CGRect?
    // ADR 0005 D114
    var caretFrame: CGRect?

    static let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
    // ADR 0005 D115
    static let webAreaRole = "AXWebArea"

    // ADR 0005 D116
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

    // ADR 0005 D117
    static func appKitRect(
        fromAccessibility rect: CGRect,
        primaryHeight: CGFloat = CGDisplayBounds(CGMainDisplayID()).height
    ) -> CGRect {
        CGRect(
            x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    var snapshot: FocusSnapshot {
        FocusSnapshot(
            pid: pid, role: role ?? "", isEditable: isEditable, isSecure: isSecure, caret: caret,
            frame: frame, caretFrame: caretFrame)
    }
}
