import AppKit

// ADR 0013 D352
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: NSRect(x: 80, y: 80, width: 240, height: 120), styleMask: [.titled],
    backing: .buffered, defer: false)
window.title = "E2E stand-in"
window.makeKeyAndOrderFront(nil)
// ADR 0013 D416
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--field"), arguments.indices.contains(index + 1) {
    let field = NSTextField(string: arguments[index + 1])
    field.frame = NSRect(x: 20, y: 48, width: 200, height: 24)
    window.contentView?.addSubview(field)
    field.selectText(nil)
}
app.activate()
app.run()
