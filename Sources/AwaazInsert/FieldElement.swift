import ApplicationServices

// ADR 0005 D253
/// The Accessibility element a field was read from, equal only to the same element.
public struct FieldElement: Equatable, @unchecked Sendable {
    private let element: AXUIElement

    public init(_ element: AXUIElement) {
        self.element = element
    }

    public static func == (lhs: FieldElement, rhs: FieldElement) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }
}
