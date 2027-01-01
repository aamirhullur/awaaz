import AwaazCore
import SwiftUI

struct HistoryEmptyView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        EmptyPage(title: "No takes yet") {
            Text(
                appState.settings.hotkey.emptyHistoryBody(
                    toggles: appState.settings.tapsToToggle)
            )
        }
    }
}
