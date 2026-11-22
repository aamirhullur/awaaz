import AwaazCore
import SwiftUI

// ADR 0007 D20
struct SettingsHistorySection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        let question = appState.keepTakesQuestion
        AwaazCard {
            // ADR 0011 D218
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

    private var keepTakes: Binding<TakeRetention> {
        Binding(
            get: { appState.settings.keepTakes },
            set: { appState.chooseKeepTakes($0) })
    }

    private var isAsking: Binding<Bool> {
        Binding(
            get: { appState.keepTakesQuestion != nil },
            set: { if !$0 { appState.keepTakesQuestion = nil } })
    }

    private static let placeholder = KeepTakesQuestion(retention: .forever, count: 0).confirmation
}
