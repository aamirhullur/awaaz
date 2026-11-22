import AppKit
import SwiftUI

// ADR 0010 D56
struct MenuBarLabel: View {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MenuBarStatusIcon(status: appState.status)
            .task {
                // ADR 0010 D57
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
