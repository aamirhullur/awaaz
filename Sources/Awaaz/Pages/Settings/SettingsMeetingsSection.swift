import AppKit
import AwaazCore
import AwaazMeetings
import SwiftUI

// ADR 0011 D388
struct SettingsMeetingsSection: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appIcons) private var icons
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var browsers: Set<String> = []

    // ADR 0017 D62
    private struct CardShape: Equatable {
        let access: CalendarAccess
        let accounts: [CalendarAccount]
        let hasRead: Bool
        let adding: CalendarModel.Adding?
    }

    var body: some View {
        let calendars = appState.calendars
        VStack(alignment: .leading, spacing: Brand.SettingsPane.cardGap) {
            SettingsCalendarCard()
            calls
        }
        .animation(
            Brand.Motion.animation(
                Brand.Motion.panelGrow, Brand.Motion.Reduced.panelGrow, reduceMotion: reduceMotion),
            value: CardShape(
                access: appState.calendarAccess, accounts: calendars.accounts,
                hasRead: calendars.hasRead, adding: calendars.adding))
    }

    private var calls: some View {
        let rules = appState.settings.callRules
        let rows = CallRuleRow.rows(rules, appName: Self.appName, isBrowser: isBrowser)
        return AwaazCard {
            VStack(spacing: 0) {
                SettingRow(
                    "Calls",
                    detail: rules.isEmpty
                        ? "When a call starts, Awaaz asks whether to keep it as text. Choose Always there, or add an app here."
                        : "Ask shows the card when a call starts. Always keeps the call without asking. Never stays quiet."
                ) {
                    addMenu(rules)
                }
                ForEach(rows) { row in
                    AwaazCardDivider()
                    self.row(row, rule: row.shown(rules[row.key] ?? .ask))
                }
            }
        }
        // ADR 0017 D35
        .task(id: Set(rules.keys)) {
            let apps = rules.keys.filter { CallApps.Service(rawValue: $0) == nil }
            browsers = await NeverMuteList.browsers(among: apps) {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
            }
        }
    }

    private func isBrowser(_ key: String) -> Bool {
        Browsers.contains(key) || browsers.contains(key)
    }

    private static func appName(_ bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(AppName.of)
    }

    private func addMenu(_ rules: [String: CallRule]) -> some View {
        let additions = CallRuleRow.additions(rules, appName: Self.appName)
        return Menu("Add App") {
            offers("Call apps", additions.apps)
            offers("In a browser", additions.services)
        }
        .fixedSize()
        .accessibilityIdentifier("settings.meetings.add")
    }

    @ViewBuilder private func offers(_ title: String, _ rows: [CallRuleRow]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { row in
                    Button(row.name) { set(row.key, .ask) }
                }
            }
        }
    }

    private func row(_ row: CallRuleRow, rule: CallRule) -> some View {
        AppRow(name: row.name, note: row.note) {
            if case .service = row.kind {
                RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                    .fill(Brand.Color.separator)
                    .overlay {
                        Image(systemName: Brand.Symbol.callService)
                            .font(Brand.Card.rowDetail)
                            .foregroundStyle(Brand.Color.textSecondary)
                    }
                    .frame(width: Brand.Window.appIconSize, height: Brand.Window.appIconSize)
                    .accessibilityHidden(true)
            } else {
                SmallAppIcon(image: icon(row))
            }
        } trailing: {
            AwaazSegmented(
                title: "Calls in \(row.name)", options: row.options,
                selection: Binding(get: { rule }, set: { set(row.key, $0) }), label: \.title
            )
            .accessibilityIdentifier("settings.meetings.\(row.key)")
        }
    }

    private func icon(_ row: CallRuleRow) -> NSImage? {
        guard case .app(let bundleID) = row.kind, row.note == nil else { return nil }
        return icons.icon(for: bundleID)
    }

    private func set(_ key: String, _ rule: CallRule) {
        appState.settings.callRules[key] = rule
    }
}

extension CallRule {
    var title: String {
        rawValue.capitalized
    }
}
