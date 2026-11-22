import AwaazCore
import Darwin

// ADR 0005 D135
struct PasteLocation {
    // ADR 0005 D136
    static let contextLength = 24

    var field: any WatchableField
    var pid: pid_t
    // ADR 0005 D137
    var range: Range<Int>
    var text: String
    var before: String
    var after: String
    // ADR 0005 D138
    var value: String

    // ADR 0005 D139
    static func readBack(_ receipt: Receipt, in field: any WatchableField) -> PasteLocation? {
        guard !field.isSecure() else { return nil }
        // ADR 0005 D140
        if let count = try? field.characterCount(), count > FieldWatchEngine.lengthCap {
            return nil
        }
        guard let value = try? field.value() else { return nil }
        let units = value.utf16.count
        guard units <= FieldWatchEngine.lengthCap else { return nil }
        let anchors = [receipt.anchorCaret, field.selection()?.lowerBound].compactMap(\.self)
        guard let range = FieldText.locate(receipt.text, in: value, near: anchors) else {
            return nil
        }
        let start = String.Index(utf16Offset: range.lowerBound, in: value)
        let end = String.Index(utf16Offset: range.upperBound, in: value)
        return PasteLocation(
            field: field, pid: field.pid, range: range, text: String(value[start..<end]),
            before: String(value[..<start].suffix(contextLength)),
            after: String(value[end...].prefix(contextLength)), value: value)
    }
}
