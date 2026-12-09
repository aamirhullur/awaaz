import AppKit

// ADR 0011 D386
final class CardAnchor: NSObject {
    var menuOpens: () -> Void = {}
    var menuCloses: () -> Void = {}
    var itemMoves: () -> Void = {}
    var highlight: (Bool) -> Void = { _ in }
    private(set) var menuTracks = false
    private let menu: NSMenu
    private let center: NotificationCenter
    private var following = false
    private static let moves = [NSWindow.didResizeNotification, NSWindow.didMoveNotification]
    private let window: () -> NSWindow?

    init(menu: NSMenu, center: NotificationCenter = .default, window: @escaping () -> NSWindow?) {
        self.menu = menu
        self.center = center
        self.window = window
        super.init()
        center.addObserver(
            self, selector: #selector(menuBegins), name: NSMenu.didBeginTrackingNotification,
            object: menu)
        center.addObserver(
            self, selector: #selector(menuEnds), name: NSMenu.didEndTrackingNotification,
            object: menu)
    }

    func follows(_ on: Bool) {
        guard on != following else { return }
        following = on
        for name in Self.moves {
            if on {
                center.addObserver(self, selector: #selector(windowMoves), name: name, object: nil)
            } else {
                center.removeObserver(self, name: name, object: nil)
            }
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
        menuCloses()
    }

    @objc private func windowMoves(_ note: Notification) {
        guard let moved = note.object as? NSWindow, moved === window() else { return }
        itemMoves()
    }
}
