import ApplicationServices
import Darwin
import Testing

@testable import AwaazCore

// ADR 0005 D255
@Suite struct AccessibilityStartOffMainTests {
    static let other: pid_t = 1

    static func pid(of element: AXUIElement?) -> pid_t? {
        guard let element else { return nil }
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    @Test func offTheMainThreadAwaazsOwnAppIsNeverMade() async {
        let own = getpid()
        let made = await Blocking.run {
            (
                own: Self.pid(of: AccessibilityStart.app(own)),
                other: Self.pid(of: AccessibilityStart.app(Self.other))
            )
        }
        #expect(made.own == nil)
        #expect(made.other == Self.other)
    }

    @MainActor @Test func onTheMainThreadAwaazsOwnAppIsMade() {
        #expect(Self.pid(of: AccessibilityStart.app(getpid())) == getpid())
    }

    @Test func offTheMainThreadTheFocusedAppIsOnlyTheOneLookedUpForTheRequest() async {
        let own = getpid()
        let found = await Blocking.run {
            (
                outside: Self.pid(of: AccessibilityStart.focusedApp()),
                other: AccessibilityStart.$focusedPID.withValue(Self.other) {
                    Self.pid(of: AccessibilityStart.focusedApp())
                },
                own: AccessibilityStart.$focusedPID.withValue(own) {
                    Self.pid(of: AccessibilityStart.focusedApp())
                }
            )
        }
        #expect(found.outside == nil)
        #expect(found.other == Self.other)
        #expect(found.own == nil)
    }

    @Test func offTheMainThreadAHitOnAwaazIsDropped() async {
        let own = getpid()
        let kept = await Blocking.run {
            (
                own: AccessibilityStart.elsewhere(AXUIElementCreateApplication(own)) != nil,
                other: AccessibilityStart.elsewhere(AXUIElementCreateApplication(Self.other))
                    != nil
            )
        }
        #expect(!kept.own)
        #expect(kept.other)
    }

    @MainActor @Test func onTheMainThreadAHitOnAwaazIsKept() {
        #expect(AccessibilityStart.elsewhere(AXUIElementCreateApplication(getpid())) != nil)
    }
}
