import AwaazCore
import Darwin
import Testing

@testable import AwaazInsert

// ADR 0005 D255
@MainActor final class FocusLookups {
    var count = 0

    var lookUp: @MainActor @Sendable () -> pid_t? {
        { [self] in
            count += 1
            return nil
        }
    }
}

// ADR 0005 D255
@MainActor @Suite struct AccessibilityRequestsTests {
    static let other: pid_t = 9

    @Test func aRequestThatReadsNoFocusMakesNoLookupOnTheMainThread() async {
        let lookups = FocusLookups()
        await AccessibilityRequests.$lookUpFocusedPID.withValue(lookups.lookUp) {
            await AccessibilityRequests.ask(Self.other) {}
        }
        #expect(lookups.count == 0)
    }

    // ADR 0005 D257
    @Test(arguments: [true, false])
    func theAppInFrontIsAskedOnlyWhereMacOSMayHideTheFocus(hides: Bool) async {
        let lookups = FocusLookups()
        let asked = await AccessibilityRequests.$mayHideFocus.withValue(hides) {
            await AccessibilityRequests.$lookUpFocusedPID.withValue(lookups.lookUp) {
                await AccessibilityRequests.askFocused(Self.other) { AccessibilityStart.focusedPID }
            }
        }
        #expect(lookups.count == 1)
        #expect(asked == (hides ? Self.other : nil))
    }

    // ADR 0005 D257
    @Test func theAppMacOSNamesIsAskedOverTheAppInFront() async {
        let asked = await AccessibilityRequests.$mayHideFocus.withValue(true) {
            await AccessibilityRequests.$lookUpFocusedPID.withValue({ 12 }) {
                await AccessibilityRequests.askFocused(Self.other) { AccessibilityStart.focusedPID }
            }
        }
        #expect(asked == 12)
    }
}
