import AppKit
import SwiftUI

/// The Settings page: the header, the tabs over a hairline as the Dictionary draws its own, and
/// under them the tab's cards, the same `AwaazCard` and `SettingRow` the Privacy page uses.
/// Every change applies as it is made, and the tab in front is remembered.
struct SettingsPage: View {
    @Environment(AppState.self) private var appState
    @AppStorage(SettingsKey.settingsTab) private var tab = SettingsTab.general

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader(Page.settings.title)
                SettingsTabBar(tabs: SettingsTab.allCases, selection: $tab)
                VStack(alignment: .leading, spacing: Brand.SettingsPane.cardGap) {
                    pane
                }
                .padding(.top, Brand.SettingsPane.bodyTop)
            }
            .padding(.horizontal, Brand.Window.pageMargin)
            .padding(.top, Brand.PageHeader.top)
            .padding(.bottom, Brand.Window.pageMargin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .flavorTitle(Page.settings.title)
        .task {
            // The Globe key and the speech model may have changed since the last look.
            await appState.refreshPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
            _ in
            Task { await appState.refreshPermissions() }
        }
    }

    @ViewBuilder private var pane: some View {
        switch tab {
        case .general: SettingsGeneralSection()
        case .keys: SettingsKeysSection()
        case .microphone: SettingsMicrophoneSection()
        case .models: SettingsModelsSection()
        case .dictionary: SettingsDictionarySection()
        case .history: SettingsHistorySection()
        }
    }
}

/// The Settings page's tabs over a hairline, the one in front underlined, as the Dictionary's
/// tabs are. A switch is instant, as a settings tab is. Each is a button VoiceOver reads with
/// its selected state, and Command 1 to 6 picks one while the page is in front.
struct SettingsTabBar: View {
    let tabs: [SettingsTab]
    @Binding var selection: SettingsTab

    var body: some View {
        HStack(alignment: .bottom, spacing: Brand.Window.tabGap) {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                button(tab, shortcut: index < 9 ? Character("\(index + 1)") : nil)
            }
            Spacer(minLength: 0)
        }
        .background(alignment: .bottom) {
            Rectangle()
                .fill(Brand.Color.separator)
                .frame(height: Brand.Panel.edgeWidth)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    @ViewBuilder private func button(_ tab: SettingsTab, shortcut: Character?) -> some View {
        let isOn = tab == selection
        let label = Button {
            selection = tab
        } label: {
            Text(tab.title)
                .font(isOn ? Brand.Font.settingsEmphasis : Brand.Font.settingsBody)
                .foregroundStyle(isOn ? Brand.Color.textPrimary : Brand.Color.textSecondary)
                .lineLimit(1)
                .padding(.bottom, Brand.Spacing.sm + Brand.Spacing.xxs)
                .overlay(alignment: .bottom) {
                    if isOn {
                        Capsule(style: .continuous)
                            .fill(Brand.Color.textPrimary)
                            .frame(height: Brand.Window.tabUnderlineHeight)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Out of the key loop, so Tab moves through the cards' controls; Command 1 to 6 and
        // VoiceOver reach them.
        .focusable(false)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityIdentifier("settings.tab.\(tab.rawValue)")
        if let shortcut {
            label.keyboardShortcut(KeyEquivalent(shortcut), modifiers: .command)
        } else {
            label
        }
    }
}
