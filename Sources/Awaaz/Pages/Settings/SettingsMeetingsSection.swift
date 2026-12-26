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
        let _ = BenchCount.hit("SettingsMeetingsSection")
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
                    detail: Text(
                        rules.isEmpty
                            ? "When a call starts, Awaaz asks whether to keep it as text. Choose Always there, or add an app here."
                            : "Ask shows the card when a call starts. Always keeps the call without asking. Never stays quiet."
                    )
                ) {
                    EmptyView()
                } trailing: {
                    addMenu(rules)
                }
                ForEach(rows) { row in
                    AwaazCardDivider()
                    self.row(row, rule: row.shown(rules[row.key] ?? .ask))
                }
            }
        }
        // ADR 0017 D35
        .task(id: Set(rules.keys)) { browsers = await Self.browsers(among: Set(rules.keys)) }
    }

    private func isBrowser(_ key: String) -> Bool {
        Browsers.contains(key) || browsers.contains(key)
    }

    // ADR 0017 D35
    static func browsers(among keys: Set<String>) async -> Set<String> {
        var found: Set<String> = []
        for key in keys.sorted() where CallApps.Service(rawValue: key) == nil {
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: key)
            if await Browsers.contains(key, at: app) { found.insert(key) }
        }
        return found
    }

    static func appName(_ bundleID: String) -> String? {
        BenchCount.hit("appName lookup")
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(AppName.of)
    }

    private func addMenu(_ rules: [String: CallRule]) -> some View {
        let additions = CallRuleRow.additions(rules, appName: Self.appName)
        return Menu("Add App") {
            if !additions.apps.isEmpty {
                Section("Call apps") {
                    ForEach(additions.apps) { app in
                        Button(app.name) { set(app.key, .ask) }
                    }
                }
            }
            if !additions.services.isEmpty {
                Section("In a browser") {
                    ForEach(additions.services) { service in
                        Button(service.name) { set(service.key, .ask) }
                    }
                }
            }
        }
        .fixedSize()
        .accessibilityIdentifier("settings.meetings.add")
    }

    private func row(_ row: CallRuleRow, rule: CallRule) -> some View {
        HStack(spacing: Brand.Spacing.md) {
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
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(row.name)
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                if let note = row.note {
                    Text(note)
                        .font(Brand.Card.rowDetail)
                        .foregroundStyle(Brand.Color.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            AwaazSegmented(
                title: "Calls in \(row.name)", options: row.options,
                selection: Binding(get: { rule }, set: { set(row.key, $0) }), label: \.title
            )
            .accessibilityIdentifier("settings.meetings.\(row.key)")
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Card.rowVerticalPadding)
        .accessibilityElement(children: .contain)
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
        switch self {
        case .ask: "Ask"
        case .always: "Always"
        case .never: "Never"
        }
    }
}
