import SwiftUI

// ADR 0009 D60
struct LearnHealthLine: View {
    let lead: String
    let counts: [DictionaryRows.HealthCount]

    var body: some View {
        let _ = BenchCount.hit("LearnHealthLine")
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.lg) {
                Text(lead)
                countsRow
            }
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                Text(lead)
                countsRow
            }
        }
        .font(Brand.Font.historyMeta)
        .foregroundStyle(Brand.Color.textTertiary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var countsRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.lg) {
            ForEach(counts, id: \.label) { count in
                Text(
                    "\(Text(count.count, format: .number).font(Brand.Font.healthCount).foregroundStyle(Brand.Color.textPrimary)) \(count.label)"
                )
                .monospacedDigit()
            }
        }
    }
}
