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
            Text(profile.rewriteLevel.title)
                .font(Brand.Font.historyMeta)
                .foregroundStyle(Brand.Color.textTertiary)
        }
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("apps.profileList." + profile.id)
    }

    private var help: String {
        profile.id == AppProfile.default.id
            ? "Every app without a profile of its own. \(profile.summary)." : "\(profile.summary)."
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
