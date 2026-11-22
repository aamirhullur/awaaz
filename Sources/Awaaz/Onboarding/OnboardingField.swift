import SwiftUI

struct OnboardingField: ViewModifier {
    var isFocused = false
    // ADR 0011 D173
    var drawnHeight: CGFloat?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: Brand.Window.onboardingFieldRadius, style: .continuous)
        // ADR 0011 D174
        content
            .background(alignment: .top) {
                ZStack {
                    if isFocused {
                        RoundedRectangle(
                            cornerRadius: Brand.Window.onboardingFieldRadius
                                + Brand.Window.onboardingFocusRing,
                            style: .continuous
                        )
                        .fill(Color.accentColor.opacity(Brand.Window.onboardingFocusRingOpacity))
                        .padding(-Brand.Window.onboardingFocusRing)
                    }
                    shape.fill(Brand.Window.onboardingControl)
                    shape.strokeBorder(Brand.Color.separator, lineWidth: Brand.Panel.edgeWidth)
                }
                .frame(height: drawnHeight)
            }
    }
}
