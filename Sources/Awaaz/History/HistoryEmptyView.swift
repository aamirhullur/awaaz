import AwaazCore
import SwiftUI

/// No takes yet: the mark, a title, and the one line that says how the first take happens.
struct HistoryEmptyView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            Image(nsImage: MenuBarIcon.idle)
                .renderingMode(.template)
                .resizable()
                .frame(width: Brand.Window.emptyMarkSize, height: Brand.Window.emptyMarkSize)
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            Text("No takes yet")
                .font(Brand.Font.emptyTitle)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(
                appState.settings.hotkey.emptyHistoryBody(
                    toggles: appState.settings.tapsToToggle)
            )
            .font(Brand.Font.settingsBody)
            .foregroundStyle(Brand.Color.textSecondary)
        }
        .padding(Brand.Spacing.xxxl)
    }
}
