import SwiftUI

struct OnboardingCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .outlined(
            Brand.Color.surface, edge: Brand.Color.separator,
            in: .rect(cornerRadius: Brand.Radius.md, style: .continuous))
    }
}
