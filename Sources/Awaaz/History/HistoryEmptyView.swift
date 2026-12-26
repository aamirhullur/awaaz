import AwaazCore
import SwiftUI

struct HistoryEmptyView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let _ = BenchCount.hit("HistoryEmptyView")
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
