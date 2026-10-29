import AppKit
import SwiftUI

/// Opens a scene's window and brings it in front of every app's windows. A menu bar app is
/// rarely the active app, and an inactive app's new window stays behind the active one; the
/// scene's window exists once the current pass ends, so the ordering, and a second activation
/// now that there is a window to give it, wait a turn. `Presence` then gives the app its Dock
/// icon if the settings ask for one. Every way into a window goes through here: the menu's
/// Takes and Settings, Cmd-comma, `--open takes`, the first launch window's Open Takes, and
/// opening the app again from Finder or Spotlight.
@MainActor
enum WindowFront {
    /// The scene environment's way to open a window, handed over by the menu bar label at
    /// launch, for callers that have none: the app delegate when the app is opened again.
    static var openWindow: OpenWindowAction?

    static func open(_ id: String, with openWindow: OpenWindowAction) {
        // An E2E run opens the window behind whatever the person is using, and never activates.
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

    /// Shows `page` in the main window, opening the window or bringing it in front.
    static func show(_ page: Page, in appState: AppState, with openWindow: OpenWindowAction) {
        appState.page = page
        open(WindowID.main, with: openWindow)
    }

    /// Opens the main window from outside any scene; false when no scene has handed over a way
    /// to open it yet.
    @discardableResult
    static func openMain() -> Bool {
        guard let openWindow else { return false }
        open(WindowID.main, with: openWindow)
        return true
    }
}
