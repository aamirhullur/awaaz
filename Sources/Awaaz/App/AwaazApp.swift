import AppKit
import SwiftUI
import os

// ADR 0010 D23
@main
enum AwaazMain {
    @MainActor static func main() {
        ProbeLaunch.runIfAsked()
        BenchControl.note("main")
        E2EMode.prepareLaunch()
        if AppState.isHeadlessLaunch {
            runHeadless()
        } else {
            AwaazApp.main()
        }
    }

    // ADR 0010 D24
    @MainActor private static func runHeadless() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        // ADR 0012 D74
        let delegate = HeadlessDelegate()
        application.delegate = delegate
        let state = AppState()
        withExtendedLifetime((state, delegate)) {
            application.run()
        }
    }
}

struct AwaazApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var appState = AppState()
    @State private var statusItem: AwaazStatusItem?
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window(AppFlavor.shown.windowTitle, id: WindowID.main) {
            MainWindow()
                .environment(appState)
        }
        .defaultSize(
            width: Brand.Window.mainDefaultSize.width,
            height: Brand.Window.mainDefaultSize.height
        )
        .windowToolbarStyle(.unified)
        // ADR 0010 D103
        .defaultLaunchBehavior(.suppressed)
        // ADR 0010 D56
        .onChange(of: appState.windowRequest, initial: true) { _, request in
            if statusItem == nil {
                launch()
            }
            guard let request else { return }
            appState.windowRequest = nil
            WindowFront.open(request, with: openWindow)
        }
        .commands {
            // ADR 0010 D26
            CommandGroup(replacing: .appSettings) {
                SettingsCommand(appState: appState)
            }
        }
    }

    // ADR 0010 D57
    private func launch() {
        statusItem = AwaazStatusItem(appState: appState)
        BenchControl.item = statusItem
        BenchControl.note("status item")
        WindowFront.openWindow = openWindow
        appState.openMainWindow = { [openWindow] in
            WindowFront.open(WindowID.main, with: openWindow)
        }
        guard AppState.opensWindowAtLaunch else { return }
        WindowFront.open(WindowID.main, with: openWindow)
    }
}

// ADR 0012 D74
final class HeadlessDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Quit.reply(to: sender)
    }
}

// ADR 0010 D27
final class AppDelegate: NSObject, NSApplicationDelegate {
    // ADR 0012 D73
    static var quit: (@MainActor () async -> Bool)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        BenchControl.note("did finish launching")
        E2EMode.applyAppearance()
        Presence.shared.start()
        // ADR 0012 D2
        guard AppFlavor.current != .unbundled, !E2EMode.isActive else { return }
        HangWatchdog.shared.start()
        CrashRelaunch.start()
        CrashNotice.start()
        // ADR 0012 D3
        if AppFlavor.current == .dev, CommandLine.arguments.contains("--freeze-drill") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                Thread.sleep(forTimeInterval: 60)
            }
        }
        // ADR 0012 D4
        if AppFlavor.current == .dev, CommandLine.arguments.contains("--crash-drill") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                fatalError("crash drill")
            }
        }
    }

    // ADR 0012 D5
    func applicationWillTerminate(_ notification: Notification) {
        CrashRelaunch.standDown()
    }

    // ADR 0012 D73
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Quit.reply(to: sender)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // ADR 0010 D28
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Logger.app.info("reopen: visible windows \(hasVisibleWindows)")
        WindowFront.openMain()
        return false
    }
}
