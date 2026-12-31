import AwaazCore

// ADR 0005 D135
struct PasteLocation {
    // ADR 0005 D137
    let range: Range<Int>
    let text: String
    // ADR 0005 D138
    let value: String

    // ADR 0005 D139
    static func readBack(_ receipt: Receipt, in field: any WatchableField) -> PasteLocation? {
        guard !field.isSecure() else { return nil }
        // ADR 0005 D140
        if let count = try? field.characterCount(), count > FieldWatchEngine.lengthCap {
            return nil
        }
        guard let value = try? field.value(), value.utf16.count <= FieldWatchEngine.lengthCap
        else { return nil }
        let anchors = [receipt.anchorCaret, field.selection()?.lowerBound].compactMap(\.self)
        guard let range = FieldText.locate(receipt.text, in: value, near: anchors) else {
            return nil
        }
        let start = String.Index(utf16Offset: range.lowerBound, in: value)
        let end = String.Index(utf16Offset: range.upperBound, in: value)
        return PasteLocation(range: range, text: String(value[start..<end]), value: value)
    }
}
