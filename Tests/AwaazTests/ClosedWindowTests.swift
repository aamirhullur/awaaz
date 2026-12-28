import AppKit
import AwaazTestSupport
import Testing

@testable import Awaaz

// ADR 0010 D40
@MainActor @Suite struct ClosedWindowTests {
    private static func window(_ identifier: String) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier(identifier)
        return window
    }

    @Test func aClosedWindowStaysClosedWhenTheOpenOnesComeForward() {
        let open = Self.window("test.open")
        let closed = Self.window("test.closed")
        defer {
            open.close()
            closed.close()
        }
        open.orderFront(nil)
        closed.orderFront(nil)
        closed.close()
        #expect(open.isVisible && !closed.isVisible)
        #expect(NSApplication.shared.windows.contains(closed), "AppKit still lists it")
        let presence = Presence(defaults: TestDefaults(), appliesPolicy: false)
        presence.bringForward()
        #expect(open.isVisible)
        #expect(!closed.isVisible)
        presence.bringForward("test.closed")
        #expect(closed.isVisible, "a window asked for by name opens")
    }
}
