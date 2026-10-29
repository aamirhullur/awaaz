import SwiftUI

/// A step's heading in the title style and its one line under it, with an optional link after
/// the line and an optional link level with the heading's trailing edge.
struct OnboardingHeading: View {
    let title: String
    let subtitle: String
    var link: OnboardingLink?
    var trailing: OnboardingLink?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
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
            // The key flip: the words crossfade on fade, while the link, which sits after the
            // line and moves as its width changes, moves on stepChange. Each fade wraps only the
            // words, so the link's frame stays with the line's spring.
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
