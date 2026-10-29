import SwiftUI

/// Step 2, and Something changed: Microphone and Accessibility with Allow, the speech model
/// downloading quietly under them, and in Something changed the Globe key when it needs fixing.
struct OnboardingPermissionsStep: View {
    let model: OnboardingModel

    var body: some View {
        let grants = model.grants
        VStack(alignment: .leading, spacing: 0) {
            OnboardingHeading(
                title: model.flow.mode == .somethingChanged
                    ? "Something changed" : "Two permissions",
                subtitle: "So it can hear you and type for you. macOS asks; the answer is yours.")
            OnboardingCard {
                PermissionRow(
                    symbol: Brand.Symbol.microphone, title: "Microphone", detail: "To hear you.",
                    state: model.microphoneRow)
                Divider().foregroundStyle(Brand.Color.separator)
                PermissionRow(
                    symbol: Brand.Symbol.accessibility, title: "Accessibility",
                    detail: "To find the text field under your cursor and paste into it.",
                    state: model.accessibilityRow)
                if model.flow.showsGlobeRow(grants) {
                    Divider().foregroundStyle(Brand.Color.separator)
                    OnboardingGlobeRow(model: model)
                }
                if model.showsEnglishRow {
                    Divider().foregroundStyle(Brand.Color.separator)
                    PermissionRow(
                        symbol: Brand.Symbol.englishModel, title: "English model",
                        detail: model.englishRowDetail, state: model.englishRow)
                }
                if model.flow.showsSpeechRow(grants) {
                    Divider().foregroundStyle(Brand.Color.separator)
                    PermissionRow(
                        symbol: Brand.Symbol.speechAssets, title: model.speechRowTitle,
                        detail: model.speechRowDetail, state: model.speechRow)
                }
            }
            if let error = model.permissions.lastError {
                Text(error)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(2)
                    .padding(.top, Brand.Spacing.sm)
            }
        }
    }
}
