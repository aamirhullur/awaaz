import SwiftUI

struct TodayHeadline: View {
    let summary: TodaySummary

    var body: some View {
        let headline = summary.headline
        let spoken = headline.spoken ?? ""
        let colored = Text(spoken).foregroundStyle(Brand.Color.listening)
        PageHeader(subtitle: summary.figures.isEmpty ? nil : figures) {
            Text("\(headline.lead)\(colored)\(headline.tail)")
                .font(Brand.Today.headline)
                .tracking(Brand.Today.headlineTracking)
                .foregroundStyle(Brand.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(headline.lead + spoken + headline.tail)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("today.headline")
        }
    }

    private var figures: Text {
        var line = Text(verbatim: "")
        for (index, figure) in summary.figures.enumerated() {
            let value = Text(figure.value)
                .fontWeight(.semibold)
                .foregroundStyle(Brand.Color.textPrimary)
            let separator = index == 0 ? "" : ", "
            line = Text("\(line)\(separator)\(value) \(figure.label)")
        }
        return line
    }
}
