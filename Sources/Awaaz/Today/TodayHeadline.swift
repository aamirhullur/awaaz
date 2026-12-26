import SwiftUI

struct TodayHeadline: View {
    let summary: TodaySummary

    var body: some View {
        let _ = BenchCount.hit("TodayHeadline")
        PageHeader(subtitle: summary.figures.isEmpty ? nil : figures) {
            heading
        }
    }

    private var heading: some View {
        sentence
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(plainSentence)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("today.headline")
    }

    private var sentence: some View {
        let headline = summary.headline
        let spoken = Text(headline.spoken ?? "").foregroundStyle(Brand.Color.listening)
        return Text("\(headline.lead)\(spoken)\(headline.tail)")
            .font(Brand.Today.headline)
            .tracking(Brand.Today.headlineTracking)
            .foregroundStyle(Brand.Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var plainSentence: String {
        let headline = summary.headline
        return headline.lead + (headline.spoken ?? "") + headline.tail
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
