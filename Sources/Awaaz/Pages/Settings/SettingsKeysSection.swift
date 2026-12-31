import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import SwiftUI

struct SettingsKeysSection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        AwaazCard {
            SettingRow(
                "Dictate",
                detail: appState.settings.tapsToToggle
                    ? "Tap to speak, tap again to type. Escape cancels."
                    : "Hold to speak, let go to type. Double-tap to lock, tap to stop. Escape cancels."
            ) {
                HotkeyField()
            }
            .accessibilityIdentifier("settings.keys.hotkey")
            AwaazCardDivider()
            SettingToggle(
                "Tap to start and stop",
                detail: "Off, hold the key for as long as you speak.",
                isOn: $appState.settings.tapsToToggle
            )
            .accessibilityIdentifier("settings.keys.tapsToToggle")
            if PermissionsModel.showsGlobeKey(hotkey: appState.settings.hotkey) {
                AwaazCardDivider()
                SettingRow(
                    "Globe key",
                    detail:
                        "macOS must not act on Fn itself. Set it to Do Nothing in Keyboard settings."
                ) {
                    globeKeyStatus
                        .modifier(
                            GrantedMotion(
                                state: appState.permissions.globeKey?.rowState(
                                    openSettings: GlobeKeyUsage.openSettings) ?? .checking))
                }
            }
        }
        AwaazCard("Shortcuts") {
            shortcut(
                "Raw mode", "Held with the key: the transcript goes in as heard, no writer.",
                .rawMode)
            AwaazCardDivider()
            shortcut(
                "Undo last take", "Removes the last paste if the text is still where it went.",
                .undoLastTake)
            AwaazCardDivider()
            shortcut(
                "Copy last take", "Puts the last take's text on the clipboard.", .copyLastTake)
        }
    }

    private func shortcut(
        _ title: String, _ detail: String, _ name: KeyboardShortcuts.Name
    ) -> some View {
        SettingRow(title, detail: detail) {
            KeyboardShortcuts.Recorder(for: name)
                .accessibilityIdentifier("settings.keys.\(name.rawValue)")
        }
    }

    @ViewBuilder private var globeKeyStatus: some View {
        switch appState.permissions.globeKey {
        case nil:
            ProgressView().controlSize(.small)
        case .doNothing?:
            SuccessLabel("Set to Do Nothing")
        case .changeInputSource?, .showEmojiAndSymbols?, .startDictation?, .systemDefault?:
            Button("Open Keyboard Settings") {
                GlobeKeyUsage.openSettings()
            }
            .buttonStyle(.awaazSmall)
            .accessibilityIdentifier("settings.keys.openKeyboardSettings")
        }
    }
}
