import AwaazCore
import SwiftUI

struct ProfileEditor: View {
    let profile: AppProfile
    let save: (AppProfile) -> Void
    let delete: (() -> Void)?

    // ADR 0006 D47
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            apps
            if delete != nil {
                row("Name", detail: "How this profile reads in the list and on a take.") {
                    TextField("Name", text: binding(\.name))
                        .labelsHidden()
                        .awaazField()
                        .frame(maxWidth: Brand.Window.tableHistoryLeadingColumnWidth * 3 / 2)
                        .accessibilityIdentifier("apps.profile.name")
                }
                .padding(.top, Brand.Spacing.xl)
            }
            if let delete {
                Button("Delete Profile...", systemImage: Brand.Symbol.delete, role: .destructive) {
                    delete()
                }
                .buttonStyle(.awaazDestructive)
                .padding(.top, Brand.Spacing.xl)
                .accessibilityIdentifier("apps.profile.delete")
            }
        }
    }

    static func heading(for profile: AppProfile) -> String {
        profile.id == AppProfile.default.id ? "Apps" : "Apps in \(profile.name)"
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Brand.Font.panelCaption.weight(.semibold))
            .tracking(Brand.Font.Tracking.panelCaption)
            .textCase(.uppercase)
            .foregroundStyle(Brand.Color.textTertiary)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(
        _ title: String, detail: String, @ViewBuilder control: () -> some View
    ) -> some View {
        VStack(spacing: 0) {
            Divider()
            // ADR 0011 D201
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Brand.Spacing.lg) {
                    titled(title, detail: detail)
                        .frame(minWidth: Brand.Window.profileRowTitleMinWidth, alignment: .leading)
                    Spacer(minLength: Brand.Spacing.sm)
                    control()
                }
                VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
                    titled(title, detail: detail)
                    control()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Brand.Spacing.md)
        }
    }

    private func titled(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.xxs / 2) {
            Text(title)
                .font(Brand.Font.settingsEmphasis)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(detail)
                .font(Brand.Font.historyMeta)
                .foregroundStyle(Brand.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
                label(Self.heading(for: profile))
                if profile.id != AppProfile.default.id {
                    Text(profile.bundleIDs.count, format: .number)
                        .font(Brand.Font.historyMeta)
                        .foregroundStyle(Brand.Color.textTertiary)
                }
            }
            if profile.id == AppProfile.default.id {
                Text("Every app without a profile of its own.")
                    .font(Brand.Font.settingsBody)
                    .foregroundStyle(Brand.Color.textSecondary)
            } else {
                ProfileAppsTable(bundleIDs: profile.bundleIDs) { bundleIDs in
                    var changed = profile
                    changed.bundleIDs = bundleIDs
                    save(changed)
                }
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppProfile, Value>) -> Binding<Value> {
        Binding(
            get: { profile[keyPath: keyPath] },
            set: { value in
                var changed = profile
                changed[keyPath: keyPath] = value
                save(changed)
            })
    }
}
