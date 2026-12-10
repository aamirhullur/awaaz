import Darwin
import Testing

@testable import AwaazInsert

// ADR 0006 D46
@Suite struct FocusTargetTests {
    static let awaaz: pid_t = 100
    static let notes: pid_t = 42
    static let launcher: pid_t = 43

    @Test func awaazHoldingTheKeysWhileAnotherAppIsInFrontReadsThatApp() {
        let read = AccessibilityFocusReader.typingIn(
            holding: Self.awaaz, front: Self.notes, own: Self.awaaz)
        #expect(read == Self.notes)
    }

    @Test func awaazInFrontReadsItsOwnField() {
        let read = AccessibilityFocusReader.typingIn(
            holding: Self.awaaz, front: Self.awaaz, own: Self.awaaz)
        #expect(read == Self.awaaz)
    }

    @Test func anotherAppsPanelWithTheKeysIsReadWhateverIsInFront() {
        let read = AccessibilityFocusReader.typingIn(
            holding: Self.launcher, front: Self.notes, own: Self.awaaz)
        #expect(read == Self.launcher)
    }

    @Test func awaazHoldingTheKeysWithNoAppInFrontReadsItself() {
        let read = AccessibilityFocusReader.typingIn(
            holding: Self.awaaz, front: nil, own: Self.awaaz)
        #expect(read == Self.awaaz)
    }
}
