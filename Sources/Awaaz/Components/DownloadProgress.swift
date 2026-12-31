import SwiftUI

struct DownloadProgress: View {
    let fraction: Double

    var body: some View {
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)))
        HStack(spacing: Brand.Spacing.xs) {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .controlSize(.small)
                .tint(Brand.Color.accent)
                .frame(width: Brand.Window.downloadBarWidth)
            Text(percent)
                .font(Brand.Font.historyMeta)
                .monospacedDigit()
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(minWidth: Brand.Window.downloadPercentWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Downloading")
        .accessibilityValue(percent)
    }
}

struct WorkingLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: Brand.Spacing.xs) {
            ProgressView().controlSize(.small)
            Text(title).foregroundStyle(Brand.Color.textSecondary)
        }
    }
}
