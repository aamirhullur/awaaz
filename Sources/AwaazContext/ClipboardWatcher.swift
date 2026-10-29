/// Tells whether the clipboard changed since a mark, without polling: the mark is a change
/// count taken when a take is armed and compared once when the context is captured.
public struct ClipboardWatcher: Sendable {
    private let pasteboard: any PasteboardReading

    /// Watches the general pasteboard.
    public init() {
        self.init(pasteboard: GeneralPasteboardReader())
    }

    /// Watches the given pasteboard; tests pass a fake.
    public init(pasteboard: some PasteboardReading) {
        self.pasteboard = pasteboard
    }

    /// The change count now, to hand to `changed(since:)` later.
    public func mark() -> Int {
        pasteboard.changeCount
    }

    /// The clipboard text if the change count moved since the mark, else nil.
    public func changed(since mark: Int) -> String? {
        guard pasteboard.changeCount != mark else { return nil }
        return pasteboard.string()
    }
}
