import SwiftUI

struct OnboardingCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let _ = BenchCount.hit("OnboardingCard")
        VStack(spacing: 0) {
            content
        }
        .background(
            Brand.Color.surface,
            in: RoundedRectangle(cornerRadius: Brand.Radius.md, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Brand.Radius.md, style: .continuous)
                .strokeBorder(Brand.Color.separator, lineWidth: Brand.Panel.edgeWidth)
        }
    }
}
