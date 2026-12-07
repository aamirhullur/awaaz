import AppKit

// ADR 0011 D386
final class CardAnchor: NSObject {
    var menuOpens: () -> Void = {}
    var itemMoves: () -> Void = {}
    var highlight: (Bool) -> Void = { _ in }
    private(set) var menuTracks = false
    private let menu: NSMenu
    private let window: () -> NSWindow?

    init(menu: NSMenu, center: NotificationCenter = .default, window: @escaping () -> NSWindow?) {
        self.menu = menu
        self.window = window
        super.init()
        center.addObserver(
            self, selector: #selector(menuBegins), name: NSMenu.didBeginTrackingNotification,
            object: menu)
        center.addObserver(
            self, selector: #selector(menuEnds), name: NSMenu.didEndTrackingNotification,
            object: menu)
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            center.addObserver(self, selector: #selector(windowMoves), name: name, object: nil)
        }
    }

    func light(_ on: Bool) {
        guard !menuTracks else { return }
        highlight(on)
    }

    @objc private func menuBegins() {
        menuTracks = true
        menuOpens()
    }

    @objc private func menuEnds() {
        menuTracks = false
    }

    @objc private func windowMoves(_ note: Notification) {
        guard let moved = note.object as? NSWindow, moved === window() else { return }
        itemMoves()
    }
}
