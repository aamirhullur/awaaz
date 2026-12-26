import SwiftUI

// ADR 0011 D234
struct PreviewLockBadge: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let _ = BenchCount.hit("PreviewLockBadge")
        Image(systemName: Brand.Symbol.lock)
            .font(.system(size: Brand.Panel.lockBadgeGlyphSize, weight: .bold))
            .foregroundStyle(Brand.Color.onAccent)
            .frame(width: Brand.Panel.lockBadgeSize, height: Brand.Panel.lockBadgeSize)
            .background(Brand.Color.listening, in: .circle)
            .layoutProbe("lockBadge")
            .background {
                Circle()
                    .fill(Brand.Color.surfaceElevated)
                    .padding(-Brand.Panel.lockBadgeRing)
            }
            .shadow(
                color: .black.opacity(Brand.Panel.contactShadowOpacity(dark: scheme == .dark)),
                radius: Brand.Panel.contactShadowRadius, y: Brand.Panel.contactShadowOffset
            )
            .accessibilityElement()
            .accessibilityLabel("Locked")
            .accessibilityIdentifier("pill.lockBadge")
    }
}
