import AppKit

/// A small app for script/regress/collect.py to dictate into, for the places TextEdit has none of: a window where nothing has the focus, and a password field.
///   stage open        a text box that starts without the focus
///   stage secret      a password field with the focus
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let isSecret = CommandLine.arguments.contains("secret")
let window = NSWindow(
    contentRect: NSRect(x: 80, y: 260, width: 420, height: 220), styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "Stage"
let label = NSTextField(labelWithString: "A window to dictate into")
label.frame = NSRect(x: 20, y: 180, width: 380, height: 20)
let field: NSTextField = isSecret ? NSSecureTextField() : NSTextField()
field.frame = NSRect(x: 20, y: 40, width: 380, height: 24)
field.setAccessibilityIdentifier("stage.field")
window.contentView?.addSubview(label)
window.contentView?.addSubview(field)
window.initialFirstResponder = nil
window.autorecalculatesKeyViewLoop = false
window.makeKeyAndOrderFront(nil)
app.activate()
DispatchQueue.main.async { window.makeFirstResponder(isSecret ? field : nil) }
app.run()
