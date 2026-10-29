import AppKit
import SwiftUI
import os

/// The entry point. A headless launch (replay, transcribe, export) never reaches SwiftUI's
/// scenes: they would put an icon in the menu bar beside the real app's own. The `isInserted`
/// form of MenuBarExtra once made SwiftUI quit the app the moment its last window went away
/// (seen 2026-09-24, before the app delegate refused to quit on last window closed); with the
/// delegate it now drives Show in menu bar, and closing the window or hiding the pill with the
/// icon out leaves the app running (checked in Awaaz Dev 2026-10-06).
@main
enum AwaazMain {
    @MainActor static func main() {
        E2EMode.prepareLaunch()
        if AppState.isHeadlessLaunch {
            runHeadless()
        } else {
            AwaazApp.main()
        }
    }

    /// Runs the job AppState starts in its init on AppKit's run loop, with no scene, window or
    /// menu bar item; the job exits the process when it is done.
    @MainActor private static func runHeadless() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let state = AppState()
        withExtendedLifetime(state) {
            application.run()
        }
    }
}

struct AwaazApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var appState = AppState()
    @State private var presence = Presence.shared

    var body: some Scene {
        // The icon's place in the menu bar: MenuBarExtra has no autosave name to set (none in
        // the macOS 27 SDK) and hands out no NSStatusItem, so AppKit's own chosen name keeps
        // the place a Cmd-drag gives it. The one item is made first every launch, so that name
        // holds; the preferred position default is AppKit's to write, never ours.
        MenuBarExtra(isInserted: $presence.showsInMenuBar) {
            MenuContent()
                .environment(appState)
        } label: {
            MenuBarLabel(appState: appState)
        }

        Window(AppFlavor.shown.windowTitle, id: WindowID.main) {
            MainWindow()
                .environment(appState)
        }
        .defaultSize(
            width: Brand.Window.mainDefaultSize.width,
            height: Brand.Window.mainDefaultSize.height
        )
        .windowToolbarStyle(.unified)
        .commands {
            // Settings is a page of the main window, so the app menu's Settings item and
            // Cmd-comma show that page rather than a Settings scene.
            CommandGroup(replacing: .appSettings) {
                SettingsCommand(appState: appState)
            }
        }
    }
}

/// The app lives in the menu bar and on the hotkey, with no window most of the time, so closing
/// the last one (the Takes window, or the preview pill hiding after a take) must never quit it.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        E2EMode.applyAppearance()
        Presence.shared.start()
        // An E2E run keeps no watchdog or crash helper: the test owns the process.
        guard AppFlavor.current != .unbundled, !E2EMode.isActive else { return }
        HangWatchdog.shared.start()
        CrashRelaunch.start()
        CrashNotice.start()
        // The freeze drill, Dev only: the main thread blocks for good five seconds after launch,
        // and the watchdog must sample, relaunch Dev without the flag, and exit.
        if AppFlavor.current == .dev, CommandLine.arguments.contains("--freeze-drill") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                Thread.sleep(forTimeInterval: 60)
            }
        }
        // The crash drill, Dev only: the app traps five seconds after launch, and the crash
        // helper must open Dev again without the flag.
        if AppFlavor.current == .dev, CommandLine.arguments.contains("--crash-drill") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                fatalError("crash drill")
            }
        }
    }

    /// A Quit, a logout, a restart or a shutdown: the crash helper goes first, so even a crash
    /// on the way out never opens the app again.
    func applicationWillTerminate(_ notification: Notification) {
        CrashRelaunch.standDown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Opening the app again, from Finder, Spotlight or `open -a`, opens the window: with the
    /// menu bar icon and the Dock icon both turned off it is the only way back in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Logger.app.info("reopen: visible windows \(hasVisibleWindows)")
        WindowFront.openMain()
        return false
    }
}
