import AwaazCore
import SwiftUI

/// The History group: how long takes are kept, and whether their audio is. A shorter Keep takes
/// for that would delete takes asks first, with how many; a longer one never asks.
struct SettingsHistorySection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        let question = appState.keepTakesQuestion
        AwaazCard {
            // The five segments sit under the row's title, where its line keeps one line.
            VStack(alignment: .leading, spacing: 0) {
                SettingRow("Keep takes for", detail: appState.settings.keepTakes.summary) {
                    EmptyView()
                }
                AwaazSegmented(
                    title: "Keep takes for", options: TakeRetention.choices,
                    selection: keepTakes, label: \.title
                )
                .accessibilityIdentifier("settings.history.keepTakesFor")
                .padding(.horizontal, Brand.Card.rowPadding)
                .padding(.bottom, Brand.Card.rowVerticalPadding + Brand.Spacing.xxs)
            }
            AwaazCardDivider()
            SettingToggle(
                "Save audio", detail: "Keep the recording with each take, encrypted, for replay.",
                isOn: $appState.settings.saveAudio
            )
            .accessibilityIdentifier("settings.history.saveAudio")
        }
        .awaazConfirmation(
            question?.confirmation ?? Self.placeholder, isPresented: isAsking
        ) {
            if let question {
                appState.confirmKeepTakes(question)
            }
        }
    }

    /// The segments read the setting and hand a choice to the app state, which may ask first.
    private var keepTakes: Binding<TakeRetention> {
        Binding(
            get: { appState.settings.keepTakes },
            set: { appState.chooseKeepTakes($0) })
    }

    /// Whether the question is up; Cancel, Escape or the confirm closing it forgets the choice.
    private var isAsking: Binding<Bool> {
        Binding(
            get: { appState.keepTakesQuestion != nil },
            set: { if !$0 { appState.keepTakesQuestion = nil } })
    }

    /// The sheet's content while no question is up, never shown.
    private static let placeholder = KeepTakesQuestion(retention: .forever, count: 0).confirmation
}
