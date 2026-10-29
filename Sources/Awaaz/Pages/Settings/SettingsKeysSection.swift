import AwaazCore
import AwaazHotkey
import KeyboardShortcuts
import SwiftUI

/// The Keys group: the push-to-talk key, the Globe key setting it needs, and the shortcuts.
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
            SettingRow(
                "Raw mode", detail: "Held with the key: the transcript goes in as heard, no writer."
            ) {
                KeyboardShortcuts.Recorder(for: .rawMode)
                    .accessibilityIdentifier("settings.keys.rawMode")
            }
            AwaazCardDivider()
            SettingRow(
                "Undo last take",
                detail: "Removes the last paste if the text is still where it went."
            ) {
                KeyboardShortcuts.Recorder(for: .undoLastTake)
                    .accessibilityIdentifier("settings.keys.undoLastTake")
            }
            AwaazCardDivider()
            SettingRow("Copy last take", detail: "Puts the last take's text on the clipboard.") {
                KeyboardShortcuts.Recorder(for: .copyLastTake)
                    .accessibilityIdentifier("settings.keys.copyLastTake")
            }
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
