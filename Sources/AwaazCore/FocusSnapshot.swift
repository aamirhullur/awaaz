import CoreGraphics
import Foundation

/// The focused Accessibility element at one moment, enough to tell whether pasting is safe and where on screen the text will land.
public struct FocusSnapshot: Sendable, Equatable, Codable {
    /// The process that owns the element.
    public var pid: pid_t
    /// The element's Accessibility role, such as AXTextField.
    public var role: String
    /// Whether the element accepts typed text.
    public var isEditable: Bool
    /// Whether the element hides its contents, such as a password field.
    public var isSecure: Bool
    /// The insertion point within the element, when known.
    public var caret: Int?
    /// The element's frame in AppKit screen coordinates (origin at the bottom left of the primary display, y up), when it reports one.
    public var frame: CGRect?
    /// The insertion point's bounds in the same coordinates, when the read asked for them (`FocusReading.snapshot(locatingCaret:)`) and the element reports them.
    public var caretFrame: CGRect?

    /// Creates a snapshot of one focused element.
    public init(
        pid: pid_t, role: String, isEditable: Bool, isSecure: Bool, caret: Int? = nil,
        frame: CGRect? = nil, caretFrame: CGRect? = nil
    ) {
        self.pid = pid
        self.role = role
        self.isEditable = isEditable
        self.isSecure = isSecure
        self.caret = caret
        self.frame = frame
        self.caretFrame = caretFrame
    }

    // ADR 0005 D210
    /// Where inserted text lands on screen: the caret when the element reports bounds for it near its frame; nil when it reports neither.
    public var insertionPoint: CGPoint? {
        if let caretFrame, !caretFrame.isNull, !caretFrame.isInfinite, caretFrame != .zero {
            let caret = CGPoint(x: caretFrame.midX, y: caretFrame.midY)
            let reach = frame?.insetBy(dx: -Self.caretReach, dy: -Self.caretReach)
            if reach?.contains(caret) ?? true {
                return caret
            }
        }
        guard let frame, !frame.isNull, !frame.isEmpty else { return nil }
        return CGPoint(x: frame.minX + frame.width / 4, y: frame.midY)
    }

    // ADR 0005 D41
    static let caretReach: CGFloat = 40
}
