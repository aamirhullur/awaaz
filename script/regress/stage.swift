// ADR 0013 D458
import AppKit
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
let menu = NSMenu()
let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
for title in ["Stage", "Edit"] { menu.addItem(withTitle: title, action: nil, keyEquivalent: "") }
menu.items[1].submenu = edit
app.mainMenu = menu
app.activate()
DispatchQueue.main.async { window.makeFirstResponder(isSecret ? field : nil) }
app.run()
