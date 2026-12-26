import AwaazCore
import SwiftUI

struct MeetingsEmptyView: View {
    var body: some View {
        let _ = BenchCount.hit("MeetingsEmptyView")
        VStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            Image(nsImage: MenuBarIcon.idle)
                .renderingMode(.template)
                .resizable()
                .frame(width: Brand.Window.emptyMarkSize, height: Brand.Window.emptyMarkSize)
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            Text("No meetings yet")
                .font(Brand.Font.emptyTitle)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(Self.body)
                .font(Brand.Font.settingsBody)
                .foregroundStyle(Brand.Color.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Brand.Meetings.emptyBodyWidth)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Brand.Spacing.xxxl)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("meetings.empty")
    }

    static let body =
        "On a call, press Record above or choose it from awaaz in the menu bar.\nWhat is said lands here as text. No audio is kept."
}
