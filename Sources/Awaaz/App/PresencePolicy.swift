import AppKit

/// The rules behind `Presence`, pure so they are tested without AppKit's windows: which windows
/// count as open, and the activation policy that follows from the Dock setting.
nonisolated enum PresencePolicy {
    /// AppKit's activation policy, named short.
    typealias ActivationPolicy = NSApplication.ActivationPolicy

    /// A Dock icon, Cmd-Tab and the app's menus for as long as the setting asks for them, with
    /// a window open or not, like any app: closing the last window keeps the icon, and only
    /// Quit takes it away. Off, the app is an accessory.
    static func activationPolicy(showsInDock: Bool) -> ActivationPolicy {
        showsInDock ? .regular : .accessory
    }

    /// Whether a window counts as open: a titled window on screen or in the Dock, such as the
    /// main window or the first launch window. Panels never count, so the pill, the preview
    /// card and the save panel come and go without taking or handing back the focus.
    static func countsAsOpen(
        isTitled: Bool, isPanel: Bool, isVisible: Bool, isMiniaturized: Bool
    ) -> Bool {
        isTitled && !isPanel && (isVisible || isMiniaturized)
    }

    /// Whether the menu bar setting is held on: awaaz keeps at least one place to come back
    /// from, so the menu bar icon cannot go while the Dock icon is off.
    static func holdsMenuBar(showsInDock: Bool, showsInMenuBar: Bool) -> Bool {
        showsInMenuBar && !showsInDock
    }

    /// Whether the Dock setting is held on, while the menu bar icon is off.
    static func holdsDock(showsInDock: Bool, showsInMenuBar: Bool) -> Bool {
        showsInDock && !showsInMenuBar
    }

    /// The menu bar setting to launch with: both off, from defaults an older build wrote, turns
    /// the menu bar icon back on so awaaz is never left with no way back.
    static func launchShowsInMenuBar(showsInDock: Bool, showsInMenuBar: Bool) -> Bool {
        showsInMenuBar || !showsInDock
    }
}
