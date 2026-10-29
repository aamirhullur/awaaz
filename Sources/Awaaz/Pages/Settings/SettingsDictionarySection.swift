import AwaazCore
import SwiftUI

/// The Dictionary group: whether Awaaz learns from the person's fixes to what it pasted. Off
/// stops the watching itself, not just the learning.
struct SettingsDictionarySection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        AwaazCard {
            SettingToggle(
                "Learn from your fixes",
                detail:
                    "Correct a misheard name where it was pasted and it can join the Dictionary. Skips terminals, code editors and password fields.",
                isOn: $appState.settings.learnFromFixes
            )
            .accessibilityIdentifier("settings.dictionary.learnFromFixes")
        }
    }
}
