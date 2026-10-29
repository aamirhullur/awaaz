import SwiftUI

/// Step 1: the icon, the name, the promise as a fact, one button.
struct OnboardingWelcomeStep: View {
    let model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: AppIcon.image)
                .resizable()
                .frame(
                    width: Brand.Window.onboardingIconSize,
                    height: Brand.Window.onboardingIconSize
                )
                .accessibilityHidden(true)
            Text("awaaz")
                .font(Brand.Font.wordmark)
                .tracking(Brand.Font.Tracking.wordmark)
                .foregroundStyle(Brand.Color.textPrimary)
                .padding(
                    .top, Brand.Spacing.md + Brand.Spacing.xxs - Brand.Window.onboardingIconMargin)
            Text("Your voice, on your Mac, and nowhere else.")
                .font(Brand.Font.title)
                .tracking(Brand.Font.Tracking.title)
                .foregroundStyle(Brand.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Brand.Spacing.lg + Brand.Spacing.xxs)
            Text(
                model.toggles
                    ? "Tap a key, say it, tap again. The words are already there."
                    : "Hold a key, say it, let go. The words are already there."
            )
            .font(Brand.Font.settingsBody)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(.top, Brand.Spacing.xs)
            Button("Set up") {
                withAnimation(Brand.Motion.stepChange(reduceMotion: reduceMotion)) {
                    model.advance()
                }
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.top, Brand.Spacing.xl - Brand.Spacing.xxs)
            Text("About a minute. Nothing you say leaves this Mac.")
                .font(Brand.Font.historyMeta)
                .tracking(Brand.Font.Tracking.historyMeta)
                .foregroundStyle(Brand.Color.textTertiary)
                .padding(.top, Brand.Spacing.lg)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
