import AwaazCore
import SwiftUI

/// The Dictionary group: whether Awaaz learns from the person's fixes to what it pasted (off
/// stops the watching itself, not just the learning), and whether a take uses the words on
/// screen.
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
            AwaazCardDivider()
            SettingToggle(
                "Use names on screen",
                detail:
                    "Names in the window you're dictating into fix sound-alike words, such as cloud for Claude. Read as each take starts and never kept.",
                isOn: $appState.settings.usesScreenWords
            )
            .accessibilityIdentifier("settings.dictionary.usesScreenWords")
        }
    }
}
