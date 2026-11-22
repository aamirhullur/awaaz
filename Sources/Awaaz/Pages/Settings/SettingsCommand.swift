import SwiftUI

struct SettingsCommand: View {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Settings...") {
            WindowFront.show(.settings, in: appState, with: openWindow)
        }
        .keyboardShortcut(",")
    }
}
