import SwiftUI

struct TodaySectionLabel: View {
    let title: String
    var link: String?
    var follow: () -> Void = {}

    var body: some View {
        let _ = BenchCount.hit("TodaySectionLabel")
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(Brand.Today.label)
                .tracking(Brand.Today.labelTracking)
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Brand.Spacing.sm)
            if let link {
                Button(link, action: follow)
                    .accessibilityIdentifier("today.link." + title.lowercased())
                    .buttonStyle(.plain)
                    .font(Brand.Today.labelLink)
                    .foregroundStyle(Brand.Color.textSecondary)
            }
        }
        .padding(.bottom, Brand.Today.labelGap)
    }
}
