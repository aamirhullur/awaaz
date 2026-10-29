import AppKit
import Observation
import os

/// How awaaz shows itself besides the pill: the menu bar icon, and a Dock icon with Cmd-Tab.
/// Both are settings, on unless turned off, and never both off: Settings holds the last one
/// on, and a launch with both off turns the icon back on. The app launches as an accessory
/// (LSUIElement) and becomes a regular app at once when Show in Dock is on; the Dock icon then
/// stays until Quit, with a window open or not, like any app. Window changes are read from
/// AppKit's notifications, filtered to the app's titled windows, to hand the focus back when
/// the last one closes; nothing is polled.
@Observable
final class Presence {
    /// The one presence, shared by the scene that shows the menu bar icon, the app delegate and
    /// Settings.
    static let shared = Presence()

    /// Whether the menu bar icon shows; the menu bar extra's `isInserted` binding.
    var showsInMenuBar: Bool {
        didSet { defaults.set(showsInMenuBar, forKey: SettingsKey.showsInMenuBar) }
    }

    /// Whether the app has a Dock icon and a place in Cmd-Tab. Off, it never does, and its
    /// windows still come to the front.
    var showsInDock: Bool {
        didSet {
            defaults.set(showsInDock, forKey: SettingsKey.showsInDock)
            applyPolicy()
        }
    }

    /// Whether one of the app's titled windows is open, on screen or in the Dock.
    private(set) var hasOpenWindow = false

    @ObservationIgnored private let defaults: UserDefaults
    /// Whether the settings move the activation policy; off for the offscreen UI tests, whose
    /// process must never become an app with a Dock icon or take the focus.
    @ObservationIgnored private let appliesPolicy: Bool
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    /// The app in front before a window of ours was brought up; it gets the focus back when the
    /// last window closes.
    @ObservationIgnored private weak var previousApp: NSRunningApplication?
    /// Whether the app has become a regular app once already. The first time goes through the
    /// Dock, as Ice does: switching from accessory to regular while active otherwise leaves the
    /// menu bar showing the previous app's menus.
    @ObservationIgnored private var hasActivatedAsRegular = false

    init(defaults: UserDefaults = .standard, appliesPolicy: Bool = true) {
        self.defaults = defaults
        self.appliesPolicy = appliesPolicy
        let storedMenuBar = defaults.object(forKey: SettingsKey.showsInMenuBar) as? Bool ?? true
        let storedDock = defaults.object(forKey: SettingsKey.showsInDock) as? Bool ?? true
        showsInDock = storedDock
        showsInMenuBar = PresencePolicy.launchShowsInMenuBar(
            showsInDock: storedDock, showsInMenuBar: storedMenuBar)
        if showsInMenuBar != storedMenuBar {
            Logger.app.info("presence: menu bar icon back on, the Dock icon was off too")
            defaults.set(true, forKey: SettingsKey.showsInMenuBar)
        }
    }

    /// Starts following the app's windows; the app delegate calls this once at launch.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.willCloseNotification,
        ]
        for name in names {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let window = note.object as? NSWindow
                    let closing = note.name == NSWindow.willCloseNotification
                    MainActor.assumeIsolated {
                        guard let window, Self.isReal(window) else { return }
                        self?.windowsChanged(closing: closing ? window : nil)
                    }
                })
        }
        windowsChanged(closing: nil)
        applyPolicy()
    }

    /// Notes the app in front before one of ours opens a window, so closing the last window
    /// hands the focus back to it.
    func rememberFrontApp() {
        guard let front = NSWorkspace.shared.frontmostApplication, front != .current else { return }
        previousApp = front
    }

    /// Activates the app and brings every real window whose identifier starts with `id` (all
    /// of them when `id` is nil) in front of every app's windows.
    func bringForward(_ id: String? = nil) {
        // An E2E run keeps its windows behind the person's apps and never activates.
        guard !E2EMode.staysInBackground else {
            windowsChanged(closing: nil)
            return
        }
        NSApplication.shared.activate()
        for window in NSApplication.shared.windows where Self.isReal(window) {
            if let id, window.identifier?.rawValue.hasPrefix(id) != true { continue }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        // A window ordered in while another app keeps the focus never becomes key, so the count
        // does not wait for that notification.
        windowsChanged(closing: nil)
    }

    /// A window that counts as one of the app's own: titled and not a panel.
    private static func isReal(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && !(window is NSPanel)
    }

    /// Counts the open windows again, leaving out one that is closing, and hands the focus back
    /// when the last one closes. The Dock icon stays either way. A hidden app (Cmd-H) keeps
    /// what it had.
    private func windowsChanged(closing: NSWindow?) {
        let application = NSApplication.shared
        guard !application.isHidden else { return }
        let open = application.windows.contains { window in
            window !== closing
                && PresencePolicy.countsAsOpen(
                    isTitled: window.styleMask.contains(.titled), isPanel: window is NSPanel,
                    isVisible: window.isVisible, isMiniaturized: window.isMiniaturized)
        }
        guard open != hasOpenWindow else { return }
        hasOpenWindow = open
        Logger.app.info("presence: window open \(open)")
        if !open {
            handFocusBack()
        }
    }

    /// Sets the activation policy the Dock setting calls for.
    private func applyPolicy() {
        guard appliesPolicy else { return }
        let application = NSApplication.shared
        let target = PresencePolicy.activationPolicy(showsInDock: showsInDock)
        guard target != application.activationPolicy() else { return }
        Logger.app.info("presence: policy \(target == .regular ? "regular" : "accessory")")
        if target == .regular {
            // A launch with no window, at login say, takes its Dock icon without the focus.
            if application.isActive || hasOpenWindow {
                activateAsRegular()
            } else {
                application.setActivationPolicy(.regular)
            }
            return
        }
        application.setActivationPolicy(.accessory)
        // Show in Dock turned off with the window open: the switch deactivates the app, and
        // the window it was turned off in stays in front.
        if hasOpenWindow {
            bringForward()
        }
    }

    /// Becomes a regular app in front, Ice's way: the first time, the Dock is activated and the
    /// app takes the focus from it a moment later; after that, straight from the app in front.
    private func activateAsRegular() {
        // An E2E run takes its Dock icon without the Dock hop or any activation.
        if E2EMode.staysInBackground {
            NSApplication.shared.setActivationPolicy(.regular)
            return
        }
        guard hasActivatedAsRegular else {
            hasActivatedAsRegular = true
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
                .first?.activate()
            Task {
                try? await Task.sleep(for: Self.dockHop)
                activateAsRegular()
            }
            return
        }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current {
            NSRunningApplication.current.activate(from: front)
        } else {
            NSApplication.shared.activate()
        }
        // The setting may have been turned off during the hop.
        guard PresencePolicy.activationPolicy(showsInDock: showsInDock) == .regular else { return }
        NSApplication.shared.setActivationPolicy(.regular)
        bringForward()
    }

    /// The last window closed while the app was in front: the app before it gets the focus,
    /// instead of an app with nothing on screen keeping it.
    private func handFocusBack() {
        let application = NSApplication.shared
        guard application.isActive, !E2EMode.staysInBackground else { return }
        if let previousApp, !previousApp.isTerminated {
            application.yieldActivation(to: previousApp)
            previousApp.activate(from: .current)
        } else {
            application.deactivate()
        }
        previousApp = nil
    }

    /// How long the first activation waits on the Dock, as Ice does.
    private static let dockHop: Duration = .milliseconds(200)
}
