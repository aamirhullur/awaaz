/// The text the focused element exposes: what is selected and its whole value.
public struct FocusedText: Sendable, Equatable {
    public var selection: String?
    public var value: String?

    public init(selection: String? = nil, value: String? = nil) {
        self.selection = selection
        self.value = value
    }
}
