import AppKit

// ADR 0013 D352
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: NSRect(x: 80, y: 80, width: 240, height: 120), styleMask: [.titled],
    backing: .buffered, defer: false)
window.title = "E2E stand-in"
window.makeKeyAndOrderFront(nil)
app.activate()
app.run()
