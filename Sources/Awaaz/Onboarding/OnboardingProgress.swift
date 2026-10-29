import SwiftUI

/// The thin line at the top of the window, one segment per step, the steps reached filled.
struct OnboardingProgress: View {
    let step: OnboardingStep

    var body: some View {
        HStack(spacing: Brand.Window.onboardingProgressGap) {
            ForEach(OnboardingStep.allCases, id: \.self) { segment in
                RoundedRectangle(
                    cornerRadius: Brand.Window.onboardingProgressRadius, style: .continuous
                )
                .fill(segment <= step ? Brand.Color.accent : Brand.Color.separator)
                .frame(height: Brand.Window.onboardingProgressHeight)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue) of \(OnboardingStep.allCases.count)")
    }
}
