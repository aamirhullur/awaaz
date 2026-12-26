import SwiftUI

struct HistoryEmptyDayRow: View {
    let model: HistoryModel

    var body: some View {
        let _ = BenchCount.hit("HistoryEmptyDayRow")
        HStack(spacing: Brand.Spacing.sm) {
            Text("No takes on this day")
                .font(Brand.Font.historyRow)
                .foregroundStyle(Brand.Color.textSecondary)
            Spacer()
            if let nearest = model.nearestDayWithTakes {
                let isEarlier = nearest < model.shownDay
                Button(
                    isEarlier ? "Earlier takes" : "Later takes",
                    systemImage: isEarlier ? Brand.Symbol.previousDay : Brand.Symbol.nextDay
                ) {
                    model.show(day: nearest, scroll: true)
                }
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
            }
        }
        .frame(minHeight: Brand.Window.historyRowHeight - Brand.Spacing.sm)
        .selectionDisabled()
    }
}
