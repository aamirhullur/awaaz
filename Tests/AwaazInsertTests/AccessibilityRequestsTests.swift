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
}
