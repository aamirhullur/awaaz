import AwaazCore
import SwiftUI

struct SettingsGeneralSection: View {
    @Environment(AppState.self) private var appState
    @State private var loginItemError: String?

    var body: some View {
        @Bindable var appState = appState
        @Bindable var presence = appState.presence
        AwaazCard {
            SettingToggle(
                "Show in menu bar", detail: menuBarDescription, isOn: $presence.showsInMenuBar
            )
            .disabled(holdsMenuBar)
            .accessibilityIdentifier("settings.general.showInMenuBar")
            AwaazCardDivider()
            SettingToggle("Show in Dock", detail: dockDescription, isOn: $presence.showsInDock)
                .disabled(holdsDock)
                .accessibilityIdentifier("settings.general.showInDock")
        }
        AwaazCard {
            SettingToggle(
                "Launch at login", detail: "Start awaaz when you log in.",
                isOn: $appState.settings.launchAtLogin
            )
            .accessibilityIdentifier("settings.general.launchAtLogin")
            .onChange(of: appState.settings.launchAtLogin) { _, enabled in
                update(launchAtLogin: enabled)
            }
            if let loginItemError {
                Text(loginItemError)
                    .font(Brand.Card.rowDetail)
                    .foregroundStyle(Brand.Color.danger)
                    .padding(.horizontal, Brand.Card.rowPadding)
                    .padding(.bottom, Brand.Card.rowVerticalPadding)
            }
            AwaazCardDivider()
            SettingRow(
                "Preview position",
                detail: "Where the pill and the card appear. Drag them to move."
            ) {
                Button("Reset") {
                    appState.resetPreviewPosition()
                }
                .buttonStyle(.awaazSmall)
                .accessibilityIdentifier("settings.general.resetPreview")
            }
        }
        .onAppear {
            // ADR 0010 D67
            guard !appState.isOffscreen else { return }
            appState.settings.launchAtLogin = LaunchAtLogin.isEnabled
        }
        LandingSettings()
        AwaazCard {
            SettingToggle(
                "Let other apps use awaaz",
                detail:
                    "Programs on this Mac can transcribe audio with the awaaz command, cleaned with your dictionary, and nothing leaves the Mac.",
                isOn: $appState.settings.answersOtherApps
            )
            .accessibilityIdentifier("settings.general.answersOtherApps")
        }
    }

    private var holdsMenuBar: Bool {
        let presence = appState.presence
        return PresencePolicy.holdsMenuBar(
            showsInDock: presence.showsInDock, showsInMenuBar: presence.showsInMenuBar)
    }

    private var holdsDock: Bool {
        let presence = appState.presence
        return PresencePolicy.holdsDock(
            showsInDock: presence.showsInDock, showsInMenuBar: presence.showsInMenuBar)
    }

    private var menuBarDescription: String {
        holdsMenuBar ? Self.menuBarHeldNote : "The awaaz icon, with the status and your last take."
    }

    private var dockDescription: String {
        if holdsDock { return Self.dockHeldNote }
        return appState.presence.showsInDock
            ? "In the Dock and in Cmd-Tab until you quit, like any app."
            : "Never in the Dock. The window still comes to the front."
    }

    static let menuBarHeldNote =
        "Stays on while the Dock icon is off. awaaz needs a place to live."
    static let dockHeldNote =
        "Stays on while the menu bar icon is off. awaaz needs a place to live."

    private func update(launchAtLogin enabled: Bool) {
        guard !appState.isOffscreen, enabled != LaunchAtLogin.isEnabled else { return }
        do {
            try LaunchAtLogin.set(enabled)
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
            appState.settings.launchAtLogin = LaunchAtLogin.isEnabled
        }
    }
}
