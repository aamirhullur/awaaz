import SwiftUI

struct OnboardingProgress: View {
    let step: OnboardingStep

    var body: some View {
        let _ = BenchCount.hit("OnboardingProgress")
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
