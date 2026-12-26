import AwaazCore
import AwaazRemote
import SwiftUI

struct OtherAppsSettings: View {
    @Environment(AppState.self) private var appState

    static let shown: [Access] = [.hearFiles, .readTakes]

    var body: some View {
        let _ = BenchCount.hit("OtherAppsSettings")
        AwaazCard(
            "Other apps",
            note: Text(
                "Apps and scripts on this Mac ask through the awaaz command. Nothing leaves the Mac, and no switch shares your snippets or deletes anything."
            )
        ) {
            ForEach(Array(Self.shown.enumerated()), id: \.element) { index, access in
                if index > 0 { AwaazCardDivider() }
                SettingToggle(access.name, detail: Self.detail(access), isOn: binding(access))
                    .accessibilityIdentifier("settings.general.otherApps.\(access.rawValue)")
            }
        }
        AwaazCard("Recent requests", note: Text(Self.recentNote)) {
            let entries = appState.recentRequests.entries
            if entries.isEmpty {
                Text("No requests yet")
                    .font(Brand.Card.rowDetail)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Brand.Card.rowPadding)
                    .padding(.vertical, Brand.Card.rowVerticalPadding)
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { AwaazCardDivider() }
                row(entry)
            }
        }
        .accessibilityIdentifier("settings.general.recentRequests")
    }

    static let recentNote =
        "Kept until Awaaz quits: who asked and for what, never what was read or heard."

    static func detail(_ access: Access) -> String {
        switch access {
        case .hearFiles:
            "Apps can send an audio file and get its text, with your dictionary applied."
        case .readTakes: "Apps can list your meetings and read every word of them."
        case .changeDictionary, .controlRecording, .meetNames: ""
        }
    }

    private func row(_ entry: RecentRequests.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.md) {
            Text(entry.callerName)
                .font(Brand.Card.rowTitle)
                .foregroundStyle(Brand.Color.textPrimary)
                .layoutPriority(1)
            Text(entry.summary)
                .font(Brand.Card.rowDetail)
                .foregroundStyle(Brand.Color.textSecondary)
            Spacer(minLength: Brand.Spacing.md)
            if entry.refused {
                Text("Refused")
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .help("\(entry.access.name) was off")
            }
            Text(entry.at, format: .dateTime.hour().minute())
                .font(Brand.Font.historyMeta)
                .foregroundStyle(Brand.Color.textTertiary)
                .monospacedDigit()
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Spacing.sm)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.spoken(entry))
    }

    static func spoken(_ entry: RecentRequests.Entry) -> String {
        let time = entry.at.formatted(date: .omitted, time: .shortened)
        let refused = entry.refused ? ", refused because \(entry.access.name) was off" : ""
        return "\(entry.callerName): \(entry.summary)\(refused), at \(time)"
    }

    private func binding(_ access: Access) -> Binding<Bool> {
        Binding(
            get: { appState.settings.otherAppsMay.contains(access) },
            set: { on in
                if on {
                    appState.settings.otherAppsMay.insert(access)
                } else {
                    appState.settings.otherAppsMay.remove(access)
                }
            })
    }
}
