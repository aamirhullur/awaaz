import AppKit

/// `NSPasteboard.general` behind `PasteboardReading`.
public struct GeneralPasteboardReader: PasteboardReading {
    public init() {}

    public var changeCount: Int {
        NSPasteboard.general.changeCount
    }

    public func string() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}
