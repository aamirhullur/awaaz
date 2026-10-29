import AwaazCore
import Darwin

/// A paste proven by reading the field back: the element held from paste time, the range the
/// text really landed in, and a little text on each side. Kept in memory only, for as long as the
/// watch on it runs.
struct PasteLocation {
    /// How many characters of context are kept on each side.
    static let contextLength = 24

    /// The element that had focus at paste time.
    var field: any WatchableField
    /// The process that owns it.
    var pid: pid_t
    /// The pasted text's UTF-16 range in the field.
    var range: Range<Int>
    /// The region's text as read back.
    var text: String
    /// Up to 24 characters just before the region.
    var before: String
    /// Up to 24 characters just after it.
    var after: String
    /// The field's whole text at read-back, which the watch narrows to its window.
    var value: String

    /// Reads `field` back and finds `receipt`'s text in it, within two units of the receipt's
    /// anchor or of the caret now. Nil for a secure field, an unreadable one, one over the
    /// length cap, or text that is not where it should be.
    static func readBack(_ receipt: Receipt, in field: any WatchableField) -> PasteLocation? {
        guard !field.isSecure() else { return nil }
        // The length first, so a long document's value is never copied out.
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
