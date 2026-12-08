import ApplicationServices

// ADR 0005 D253
/// The Accessibility element a field was read from, equal only to the same element.
public struct FieldElement: Equatable, @unchecked Sendable {
    let element: AXUIElement
    // ADR 0005 D254
    /// The process that owns the element, nil when it cannot say.
    public let pid: pid_t?

    public init(_ element: AXUIElement) {
        self.element = element
        pid = AccessibilityLandingFinder.owner(of: element)
    }

    public static func == (lhs: FieldElement, rhs: FieldElement) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }
}
