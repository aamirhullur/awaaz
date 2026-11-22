import AppKit
import SwiftUI

// ADR 0010 D50
@MainActor
enum WindowFront {
    // ADR 0010 D51
    static var openWindow: OpenWindowAction?

    static func open(_ id: String, with openWindow: OpenWindowAction) {
        // ADR 0013 D24
        guard !E2EMode.staysInBackground else {
            openWindow(id: id)
            return
        }
        Presence.shared.rememberFrontApp()
        NSApplication.shared.activate()
        openWindow(id: id)
        Task { @MainActor in
            Presence.shared.bringForward(id)
        }
    }

    static func show(_ page: Page, in appState: AppState, with openWindow: OpenWindowAction) {
        appState.page = page
        open(WindowID.main, with: openWindow)
    }

    @discardableResult
    static func openMain() -> Bool {
        guard let openWindow else { return false }
        open(WindowID.main, with: openWindow)
        return true
    }
}
