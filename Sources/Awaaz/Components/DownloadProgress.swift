import SwiftUI

/// A download's share as a short bar and a percentage, for the English model in onboarding and
/// Settings.
struct DownloadProgress: View {
    let fraction: Double

    var body: some View {
        HStack(spacing: Brand.Spacing.xs) {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .controlSize(.small)
                .tint(Brand.Color.accent)
                .frame(width: Brand.Window.downloadBarWidth)
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                .font(Brand.Font.historyMeta)
                .monospacedDigit()
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(minWidth: Brand.Window.downloadPercentWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Downloading")
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}
