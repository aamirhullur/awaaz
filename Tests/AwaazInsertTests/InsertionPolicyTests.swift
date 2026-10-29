import AwaazCore
import Testing

@testable import AwaazInsert

@Suite struct InsertionPolicyTests {
    static let editable = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 3)
    static let readOnly = FocusSnapshot(
        pid: 42, role: "AXStaticText", isEditable: false, isSecure: false, caret: nil)
    static let secure = FocusSnapshot(
        pid: 42, role: "AXTextField", isEditable: true, isSecure: true, caret: 0)
    static let otherApp = FocusSnapshot(
        pid: 99, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)
    static let otherRole = FocusSnapshot(
        pid: 42, role: "AXTextField", isEditable: true, isSecure: false, caret: 0)

    @Test(arguments: [editable, otherApp, otherRole])
    func pastesIntoWhateverEditableElementHasFocusAtRelease(now: FocusSnapshot) {
        #expect(InsertionPolicy.decide(now: now) == .paste)
    }

    @Test func refusesWhenNothingIsFocused() {
        #expect(
            InsertionPolicy.decide(now: nil)
                == .clipboardOnly(reason: "No element has keyboard focus."))
    }

    @Test func refusesReadOnlyElements() {
        let decision = InsertionPolicy.decide(now: Self.readOnly)
        guard case .clipboardOnly(let reason) = decision else {
            Issue.record("expected clipboardOnly, got \(decision)")
            return
        }
        #expect(reason.contains("AXStaticText"))
        #expect(reason.contains("does not accept typed text"))
    }

    @Test func refusesSecureFieldsWithoutACopy() {
        #expect(
            InsertionPolicy.decide(now: Self.secure)
                == .refuse(reason: "The focused field is a password field."))
    }

    @Test func aSecureFieldThatClaimsNoTextIsStillRefusedNotCopied() {
        var now = Self.secure
        now.isEditable = false
        #expect(
            InsertionPolicy.decide(now: now)
                == .refuse(reason: "The focused field is a password field."))
    }

    @Test func everyRefusalHasAReadableReason() {
        for now in [nil, Self.readOnly, Self.secure] {
            let reason: String
            switch InsertionPolicy.decide(now: now) {
            case .clipboardOnly(let text), .refuse(let text):
                reason = text
            case .paste:
                Issue.record("expected a refusal for \(String(describing: now))")
                continue
            }
            #expect(reason.count > 10)
            #expect(reason.hasSuffix("."))
        }
    }
}
