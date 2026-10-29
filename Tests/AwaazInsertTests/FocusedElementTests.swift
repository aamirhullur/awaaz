import ApplicationServices
import AwaazCore
import Testing

@testable import AwaazInsert

@Suite struct FocusedElementTests {
    func element(
        role: String? = "AXTextField", subrole: String? = nil, value: FocusedElement.Value = .text,
        valueSettable: Bool = false, selectionSettable: Bool = false, caret: Int? = 5
    ) -> FocusedElement {
        FocusedElement(
            pid: 7, role: role, subrole: subrole, value: value, isValueSettable: valueSettable,
            isSelectedTextSettable: selectionSettable, caret: caret)
    }

    @Test func settableValueMakesAnyRoleEditable() {
        let snapshot = element(role: "AXGroup", valueSettable: true).snapshot
        #expect(snapshot.isEditable)
        #expect(snapshot.role == "AXGroup")
        #expect(snapshot.pid == 7)
        #expect(snapshot.caret == 5)
        #expect(!snapshot.isSecure)
    }

    @Test(arguments: [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole])
    func textRolesAreEditableEvenWhenTheValueIsNotSettable(role: String) {
        #expect(element(role: role, value: .none).isEditable)
    }

    @Test func webAreaNeedsTheContenteditableHint() {
        #expect(!element(role: FocusedElement.webAreaRole, value: .none).isEditable)
        #expect(
            element(role: FocusedElement.webAreaRole, value: .none, selectionSettable: true)
                .isEditable)
    }

    @Test(arguments: ["AXButton", "AXStaticText", "AXGroup", "AXWindow"])
    func otherRolesAreNotEditable(role: String) {
        #expect(!element(role: role, value: .none, selectionSettable: true).isEditable)
    }

    @Test func nonTextValueIsNeverEditable() {
        #expect(!element(role: kAXTextFieldRole, value: .other, valueSettable: true).isEditable)
    }

    @Test func secureSubroleIsFlagged() {
        let snapshot = element(subrole: kAXSecureTextFieldSubrole).snapshot
        #expect(snapshot.isSecure)
        #expect(snapshot.isEditable)
    }

    @Test func missingRoleBecomesAnEmptyString() {
        let snapshot = element(role: nil, value: .none, caret: nil).snapshot
        #expect(snapshot.role == "")
        #expect(!snapshot.isEditable)
        #expect(snapshot.caret == nil)
    }

    @Test func framesCarryIntoTheSnapshot() {
        var focused = element()
        focused.frame = CGRect(x: 10, y: 20, width: 300, height: 24)
        focused.caretFrame = CGRect(x: 60, y: 22, width: 1, height: 18)
        let snapshot = focused.snapshot
        #expect(snapshot.frame == focused.frame)
        #expect(snapshot.caretFrame == focused.caretFrame)
    }

    @Test func accessibilityRectsFlipToAppKitCoordinates() {
        let flipped = FocusedElement.appKitRect(
            fromAccessibility: CGRect(x: 100, y: 50, width: 200, height: 30), primaryHeight: 1000)
        #expect(flipped == CGRect(x: 100, y: 920, width: 200, height: 30))
        let secondScreenAbove = FocusedElement.appKitRect(
            fromAccessibility: CGRect(x: 0, y: -400, width: 50, height: 100), primaryHeight: 1000)
        #expect(secondScreenAbove == CGRect(x: 0, y: 1300, width: 50, height: 100))
    }

    @Test func seenProcessesReportTheFirstSightingOnly() {
        let seen = SeenProcesses()
        #expect(seen.firstSighting(of: 1))
        #expect(!seen.firstSighting(of: 1))
        #expect(seen.firstSighting(of: 2))
        #expect(!seen.firstSighting(of: 2))
    }
}
