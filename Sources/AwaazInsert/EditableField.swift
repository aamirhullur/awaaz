/// What an undo needs to know about the element with keyboard focus.
public struct EditableField: Sendable, Equatable {
    /// Whether the element takes typed text.
    public var isEditable: Bool
    /// Whether it is a password field; its value is then never read.
    public var isSecure: Bool
    /// Whether its selected text attribute can be set, which deletes without a key stroke.
    public var isSelectedTextSettable: Bool
    /// The element's text, nil when Accessibility does not expose it or the field is secure.
    public var value: String?
    /// Whether it is part of a web page (a browser, an Electron app, a web view), or the page itself.
    public var isWebContent: Bool

    public init(
        isEditable: Bool, isSecure: Bool, isSelectedTextSettable: Bool, value: String?,
        isWebContent: Bool = false
    ) {
        self.isEditable = isEditable
        self.isSecure = isSecure
        self.isSelectedTextSettable = isSelectedTextSettable
        self.value = value
        self.isWebContent = isWebContent
    }
}
