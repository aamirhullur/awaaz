import AppKit

// ADR 0012 D69
enum ModalLoop {
    static func press(_ button: NSButton) {
        button.performClick(nil)
    }

    static func click(
        pressing press: @escaping @MainActor (NSButton) -> Void = press,
        _ prepare: @escaping () -> NSButton?, then done: @escaping () -> Void
    ) {
        run {
            guard let button = prepare() else { return }
            press(button)
            done()
        }
    }

    static func popUp(_ menu: NSMenu, at point: NSPoint, in view: NSView) {
        run { _ = menu.popUp(positioning: nil, at: point, in: view) }
    }

    static func choose(_ panel: NSOpenPanel, then done: @escaping (URL?) -> Void) {
        run { done(panel.runModal() == .OK ? panel.url : nil) }
    }

    static func run(_ loop: @escaping () -> Void) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue, loop)
        CFRunLoopWakeUp(main)
    }
}
