import AwaazCore
import SwiftUI

struct EmptyPage<Message: View>: View {
    let title: String
    @ViewBuilder let message: Message

    var body: some View {
        VStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            Image(nsImage: MenuBarIcon.idle)
                .renderingMode(.template)
                .resizable()
                .frame(width: Brand.Window.emptyMarkSize, height: Brand.Window.emptyMarkSize)
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(Brand.Font.emptyTitle)
                .foregroundStyle(Brand.Color.textPrimary)
            message
                .font(Brand.Font.settingsBody)
                .foregroundStyle(Brand.Color.textSecondary)
        }
        .padding(Brand.Spacing.xxxl)
    }
}
