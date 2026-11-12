import SwiftUI

/// The lock of a locked take: a listening disc with the lock in onAccent, ringed in the panel's
/// surface so it reads as its own object sitting on the panel's corner. Never a control: the
/// panel takes no clicks, so it always shows the lock and never a close mark.
struct PreviewLockBadge: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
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
