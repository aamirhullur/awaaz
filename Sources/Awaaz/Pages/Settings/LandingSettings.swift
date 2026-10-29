import AppKit
import AwaazCore
import SwiftUI

/// General's Smart landing card: where a take goes when no text field is focused at release,
/// one switch per landing step, then the boxes learned per app with Forget.
struct LandingSettings: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        AwaazCard(
            "When no text field is focused",
            note: Text(
                "Never into a password field. With all three off, takes go to the clipboard.")
        ) {
            SettingToggle(
                "Paste where you point",
                detail: "Rest the pointer on a text box and talk. No click needed.",
                isOn: $appState.settings.landsWherePointed
            )
            .accessibilityIdentifier("settings.general.landsWherePointed")
            AwaazCardDivider()
            SettingToggle(
                "Remember the box you use in each app",
                detail:
                    "After a few pastes into the same box, takes go there even when you forgot to click it. Never in terminals or code editors.",
                isOn: $appState.settings.remembersBoxes
            )
            .accessibilityIdentifier("settings.general.remembersBoxes")
            AwaazCardDivider()
            SettingToggle(
                "Carry the take to your next click",
                detail:
                    "If awaaz is not sure, click any text box within 10 seconds and the take drops there.",
                isOn: $appState.settings.carriesToClick
            )
            .accessibilityIdentifier("settings.general.carriesToClick")
        }
        let apps = appState.coordinator.boxes.memory.trustedApps
        if appState.settings.remembersBoxes, !apps.isEmpty {
            AwaazCard("Remembered boxes") {
                ForEach(Array(apps.enumerated()), id: \.element.bundleID) { index, app in
                    if index > 0 { AwaazCardDivider() }
                    row(key: app.bundleID, name: app.name, box: app.box)
                }
            }
        }
    }

    /// One app's box, or one site's in a browser; `key` is what it is remembered under.
    private func row(key: String, name: String, box: BoxMemory.Box) -> some View {
        let bundleID = BoxesModel.bundleID(ofKey: key)
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        return HStack(spacing: Brand.Spacing.md) {
            SmallAppIcon(image: installed == nil ? nil : AppIconLookup.icon(for: bundleID))
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(name)
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(Self.describe(box))
                    .font(Brand.Card.rowDetail)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Forget") { appState.coordinator.boxes.forget(key) }
                .buttonStyle(.awaazSmall)
                .help(
                    "Forget the box takes go into in \(name); it is learned again from your next pastes"
                )
                .accessibilityLabel("Forget \(name)'s box")
                .accessibilityIdentifier("settings.general.boxes.\(key).forget")
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Card.rowVerticalPadding)
        .accessibilityElement(children: .contain)
    }

    /// The box in a line: its name as the app shows it, and how many takes went in.
    static func describe(_ box: BoxMemory.Box) -> String {
        let name = box.print.placeholder ?? box.print.label ?? "Text box"
        let pastes = box.pastes == 1 ? "1 paste" : "\(box.pastes) pastes"
        return "\(name), \(pastes)"
    }
}
