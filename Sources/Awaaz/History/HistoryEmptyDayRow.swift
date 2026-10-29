import SwiftUI

/// The list's line for a shown day without takes, with the arrow to the nearest day that has
/// some.
struct HistoryEmptyDayRow: View {
    let model: HistoryModel

    var body: some View {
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
