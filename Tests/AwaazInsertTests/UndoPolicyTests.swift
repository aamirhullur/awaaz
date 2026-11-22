import AwaazCore
import Foundation
import Testing

@testable import AwaazInsert

@Suite struct UndoPolicyTests {
    static let receipt = Receipt(
        appName: "Notes", bundleID: "com.apple.Notes", text: "Hello there.",
        insertedAt: Date(timeIntervalSince1970: 1_000), anchorCaret: 16)
    static let field = EditableField(
        isEditable: true, isSecure: false, isSelectedTextSettable: true,
        value: "Hi. Hello there. More")

    @Test(
        "the pasted text is found only where it was pasted",
        arguments: [
            ("Hi. Hello there.", "Hello there.", 16 as Int?, 4..<16 as Range<Int>?),
            ("Hi. Hello there. And more typed", "Hello there.", 16, 4..<16),
            ("Hello there.", "Hello there.", 12, 0..<12),
            // ADR 0005 D181
            ("Oh hi. Hello there.", "Hello there.", 16, nil),
            ("i. Hello there.", "Hello there.", 16, nil),
            ("Hi. Hello thare.", "Hello there.", 16, nil),
            ("Hello there. Hi. ", "Hello there.", 16, nil),
            ("Hi. Hello there.", "Hello there.", nil, nil),
            ("Hi. Hello there.", "Hello there.", 40, nil),
            ("Hi.", "Hello there.", 3, nil),
            ("Hi. Hello there.", "", 16, nil),
            ("\u{1F600} ok", " ok", 5, 2..<5),
            ("a\u{1F600}b", "\u{1F600}", 3, 1..<3),
            // ADR 0005 D182
            ("Hi. Hello there.\u{A0}", "Hello there. ", 17, 4..<17),
            ("Hi. Hello there. ", "Hello there.\u{A0}", 17, nil),
        ])
    func locates(value: String, pasted: String, anchor: Int?, expected: Range<Int>?) {
        #expect(UndoPolicy.range(of: pasted, in: value, anchor: anchor) == expected)
    }

    @Test("a field still holding the pasted text in the same app is deleted from")
    func provenTextDeletes() {
        let decision = UndoPolicy.decide(
            receipt: Self.receipt, frontmostBundleID: "com.apple.Notes", field: Self.field)
        #expect(decision == .delete(4..<16))
    }

    @Test(
        "every failed check refuses",
        arguments: [
            ("com.apple.mail" as String?, field as EditableField?),
            (nil, field),
            ("com.apple.Notes", nil),
            (
                "com.apple.Notes",
                EditableField(
                    isEditable: true, isSecure: true, isSelectedTextSettable: true, value: nil)
            ),
            (
                "com.apple.Notes",
                EditableField(
                    isEditable: false, isSecure: false, isSelectedTextSettable: false,
                    value: "Hi. Hello there. More")
            ),
            (
                "com.apple.Notes",
                EditableField(
                    isEditable: true, isSecure: false, isSelectedTextSettable: true, value: nil)
            ),
            (
                "com.apple.Notes",
                EditableField(
                    isEditable: true, isSecure: false, isSelectedTextSettable: true,
                    value: "Hi. Hello, there. More")
            ),
        ])
    func failedChecksRefuse(frontmost: String?, field: EditableField?) {
        let decision = UndoPolicy.decide(
            receipt: Self.receipt, frontmostBundleID: frontmost, field: field)
        guard case .refuse = decision else {
            Issue.record("expected a refusal, got \(decision)")
            return
        }
    }

    @Test("a receipt without a bundle id is never undone")
    func receiptWithoutAppRefuses() {
        var receipt = Self.receipt
        receipt.bundleID = nil
        let decision = UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: nil, field: Self.field)
        #expect(decision == .refuse(reason: "The app the text went to is not in front."))
    }
}
