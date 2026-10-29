import AwaazContext

/// A pasteboard frozen at one change count and one string.
struct FakePasteboardReader: PasteboardReading {
    var changeCount: Int
    var text: String?

    func string() -> String? {
        text
    }
}
