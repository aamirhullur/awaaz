import SwiftUI

/// The line under the Dictionary's table counting what else learning from fixes has done since
/// it came on, beside learned and put back in the strip above, so it is plain whether it helps:
/// if undone, removed and reverted climb toward learned, it is guessing. One line when it fits,
/// the counts under the lead when not.
struct LearnHealthLine: View {
    let lead: String
    let counts: [DictionaryRows.HealthCount]

    var body: some View {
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
