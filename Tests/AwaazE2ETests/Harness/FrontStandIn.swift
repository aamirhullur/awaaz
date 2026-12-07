import AppKit
import Foundation

// ADR 0013 D352
enum FrontStandIn {
    static func inFront<T>(_ body: () async throws -> T) async throws -> T {
        let before = NSWorkspace.shared.frontmostApplication
        let app = NSApplication.shared
        let policy = app.activationPolicy()
        app.setActivationPolicy(.regular)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 120), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "E2E stand-in"
        window.setFrameOrigin(NSPoint(x: 80, y: 80))
        window.makeKeyAndOrderFront(nil)
        app.activate()
        defer {
            window.close()
            app.setActivationPolicy(policy)
            before?.activate()
        }
        try await Wait.until("the stand-in window in front") { SystemFocus.frontPID == getpid() }
        return try await body()
    }
}
