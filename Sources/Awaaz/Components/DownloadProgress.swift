import SwiftUI

struct DownloadProgress: View {
    let fraction: Double

    var body: some View {
        let _ = BenchCount.hit("DownloadProgress")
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
