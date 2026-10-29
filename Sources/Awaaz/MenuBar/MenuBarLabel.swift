import AppKit
import SwiftUI

/// The menu bar icon for the app's state. It is the one view alive from launch, so it also opens
/// the window when `--open takes` asked for it, and whenever something that cannot open a scene
/// itself, the first launch window's Open Takes, asks through `AppState.windowRequest`.
struct MenuBarLabel: View {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MenuBarStatusIcon(status: appState.status)
            .task {
                // The one view alive from launch hands the app a way to open the window from
                // code that has no scene environment, such as the first launch window.
                appState.openMainWindow = { open(WindowID.main) }
                WindowFront.openWindow = openWindow
                guard AppState.opensWindowAtLaunch else { return }
                open(WindowID.main)
            }
            .onChange(of: appState.windowRequest) { _, id in
                guard let id else { return }
                appState.windowRequest = nil
                open(id)
            }
    }

    private func open(_ id: String) {
        WindowFront.open(id, with: openWindow)
    }
}
