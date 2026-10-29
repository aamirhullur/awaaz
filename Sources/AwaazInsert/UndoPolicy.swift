import AwaazCore

/// The undo guard: pure rules that prove the pasted text is still where it went before anything
/// is deleted.
public enum UndoPolicy {
    /// Deletes only in the app the text went to, in an editable, non-secure element whose value
    /// is readable and still holds the pasted text where it was pasted.
    public static func decide(
        receipt: Receipt, frontmostBundleID: String?, field: EditableField?
    ) -> UndoDecision {
        guard let bundleID = receipt.bundleID, bundleID == frontmostBundleID else {
            return .refuse(reason: "The app the text went to is not in front.")
        }
        guard let field else {
            return .refuse(reason: "No element has keyboard focus.")
        }
        guard !field.isSecure else {
            return .refuse(reason: "The focused field is a password field.")
        }
        guard field.isEditable else {
            return .refuse(reason: "The focused element does not accept typed text.")
        }
        guard let value = field.value else {
            return .refuse(reason: "The focused field's text cannot be read.")
        }
        guard let range = range(of: receipt.text, in: value, anchor: receipt.anchorCaret) else {
            return .refuse(reason: "The pasted text is no longer where it was pasted.")
        }
        return .delete(range)
    }

    /// The UTF-16 range of `pasted` in `value` when it still ends at `anchor`, the caret right
    /// after the paste. Where the caret is now does not change the answer: if it has not moved
    /// the text ends at it, and if it has, typing after the text leaves it at the same offset
    /// while anything typed or deleted before it moves it, so the same offset is the proof that
    /// the text before it is unchanged. A moved text is never looked for elsewhere. A pasted
    /// space read back as a no-break space still matches: browsers' editable fields keep a
    /// trailing space that way, and every take ends in one.
    public static func range(of pasted: String, in value: String, anchor: Int?) -> Range<Int>? {
        guard let anchor, !pasted.isEmpty else { return nil }
        let units = Array(value.utf16)
        let start = anchor - pasted.utf16.count
        guard start >= 0, anchor <= units.count,
            units[start..<anchor].elementsEqual(pasted.utf16, by: sameUnit)
        else { return nil }
        return start..<anchor
    }

    /// Whether a unit read back from the field is the pasted one.
    private static func sameUnit(_ read: UInt16, _ pasted: UInt16) -> Bool {
        read == pasted || (read == noBreakSpace && pasted == space)
    }

    private static let space: UInt16 = 0x20
    private static let noBreakSpace: UInt16 = 0xA0
}
