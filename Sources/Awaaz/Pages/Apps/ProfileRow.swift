import AppKit
import AwaazCore
import SwiftUI

struct ProfileRow: View {
    let profile: AppProfile

    var body: some View {
        HStack(spacing: Brand.Spacing.sm) {
            if profile.id == AppProfile.default.id {
                everyOtherApp
            } else {
                SmallAppIcon(image: icon)
            }
            Text(profile.listName)
                .font(Brand.Font.settingsBody)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
            Spacer(minLength: Brand.Spacing.xs)
            if profile.id != AppProfile.default.id {
                Text(profile.bundleIDs.count, format: .number)
                    .font(Brand.Font.historyMeta)
                    .monospacedDigit()
                    .foregroundStyle(Brand.Color.textTertiary)
                    .accessibilityLabel(profile.summary)
            }
        }
        .help("\(profile.summary).")
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("apps.profileList." + profile.id)
    }

    private var everyOtherApp: some View {
        RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
            .fill(Brand.Color.separator)
            .overlay {
                Image(systemName: Brand.Symbol.everyOtherApp)
                    .font(Brand.Font.learnedChip)
                    .foregroundStyle(Brand.Color.textSecondary)
            }
            .frame(width: Brand.Window.appIconSize, height: Brand.Window.appIconSize)
            .accessibilityHidden(true)
    }

    private var icon: NSImage? {
        profile.bundleIDs.lazy.compactMap(AppIconLookup.icon(for:)).first
    }
}
