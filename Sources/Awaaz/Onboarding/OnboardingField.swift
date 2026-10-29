import SwiftUI

/// The text field look: a white control on the paper with a hairline edge, and the accent halo
/// while it has focus.
struct OnboardingField: ViewModifier {
    var isFocused = false
    /// The height the field draws at from its top edge, when it is not the height of its frame:
    /// the try-it field draws taller than the room it holds, so the landing can settle it without
    /// moving what sits under it. Nil draws the frame.
    var drawnHeight: CGFloat?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: Brand.Window.onboardingFieldRadius, style: .continuous)
        // The fill and the edge sit behind the text in one flexible layer, so the drawn height
        // can change on a spring while the text stays where it rests.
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
