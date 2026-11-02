import Foundation

/// Everything on a pasteboard: one dictionary per item, pasteboard type to data.
public struct PasteboardContents: Sendable, Equatable {
    /// The UTF-8 plain text type, `NSPasteboard.PasteboardType.string`.
    public static let stringType = "public.utf8-plain-text"
    /// Marks the item as transient so clipboard managers skip it.
    public static let transientType = "org.nspasteboard.TransientType"
    /// Marks the item as concealed so clipboard managers and history skip it.
    public static let concealedType = "org.nspasteboard.ConcealedType"
    /// Marks a take awaaz left on the clipboard for the person to paste, so a later paste puts
    /// it back.
    public static let takeType = "com.razah.awaaz.take"
    public var items: [[String: Data]]

    public init(items: [[String: Data]]) {
        self.items = items
    }

    /// What goes back on the pasteboard after a paste. Nothing when an item is concealed: put
    /// back as a new change, a password manager's secret would outlive its auto-clear. A take
    /// awaaz copied is concealed too, but it is no one's secret: the next take's paste wiped it
    /// before anyone pressed Cmd+V (2026-11-02). Otherwise everything as it was, images and rich
    /// text included, transient markers and all.
    var restorable: PasteboardContents {
        items.contains(where: { $0[Self.concealedType] != nil && $0[Self.takeType] == nil })
            ? PasteboardContents(items: []) : self
    }

    /// One text item carrying the transient and concealed markers.
    public static func text(_ text: String) -> PasteboardContents {
        PasteboardContents(items: [
            [stringType: Data(text.utf8), transientType: Data(), concealedType: Data()]
        ])
    }

    /// A take left on the clipboard: the text item, also marked as awaaz's take.
    public static func copiedTake(_ text: String) -> PasteboardContents {
        var contents = Self.text(text)
        contents.items[0][takeType] = Data()
        return contents
    }
}
