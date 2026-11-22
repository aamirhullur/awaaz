import AwaazContext

struct FakePasteboardReader: PasteboardReading {
    var changeCount: Int
    var text: String?

    func string() -> String? {
        text
    }
}
