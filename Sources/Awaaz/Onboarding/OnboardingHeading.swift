import SwiftUI

struct OnboardingHeading: View {
    let title: String
    let subtitle: String
    var link: OnboardingLink?
    var trailing: OnboardingLink?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let _ = BenchCount.hit("OnboardingHeading")
        VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(Brand.Font.title)
                    .tracking(Brand.Font.Tracking.title)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .contentTransition(.opacity)
                if let trailing {
                    Spacer()
                    Button(trailing.title, action: trailing.action)
                        .buttonStyle(.link)
                        .contentTransition(.opacity)
                }
            }
            // ADR 0011 D182
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs) {
                Text(subtitle)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .animation(Brand.Motion.fade, value: subtitle)
                if let link {
                    Button(action: link.action) {
                        Text(link.title)
                            .contentTransition(.opacity)
                            .animation(Brand.Motion.fade, value: link.title)
                    }
                    .buttonStyle(.link)
                }
            }
            .font(Brand.Font.settingsBody)
            .animation(Brand.Motion.stepChange(reduceMotion: reduceMotion), value: subtitle)
        }
        .padding(.bottom, Brand.Window.onboardingSubtitleBottom)
    }
}
