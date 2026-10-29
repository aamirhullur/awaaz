import SwiftUI

/// This week: a quiet list of the week's facts, each over a hairline, the values in mono.
struct TodayWeekList: View {
    let facts: [TodaySummary.Fact]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodaySectionLabel(title: "This week")
            ForEach(facts) { fact in
                VStack(spacing: 0) {
                    Divider()
                    HStack(alignment: .firstTextBaseline) {
                        Text(fact.label)
                            .font(Brand.Today.weekLabel)
                            .foregroundStyle(Brand.Color.textSecondary)
                        Spacer(minLength: Brand.Spacing.sm)
                        Text(fact.value)
                            .font(Brand.Today.weekValue)
                            .foregroundStyle(Brand.Color.textPrimary)
                    }
                    .padding(.vertical, Brand.Today.weekRowPadding)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("today.week." + fact.label.lowercased())
            }
        }
    }
}
