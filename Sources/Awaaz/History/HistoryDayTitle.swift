import SwiftUI

struct HistoryDayTitle: View {
    let model: HistoryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let _ = BenchCount.hit("HistoryDayTitle")
        // ADR 0011 D127
        HStack(spacing: Brand.Spacing.xxs) {
            arrow("Previous day", Brand.Symbol.previousDay, enabled: true) {
                showDay(offsetBy: -1)
            }
            Text(model.shownDayTitle)
                .contentTransition(.opacity)
                .lineLimit(1)
                .minimumScaleFactor(Self.narrowestScale)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("takes.dayTitle")
            arrow("Next day", Brand.Symbol.nextDay, enabled: model.canShowNextDay) {
                showDay(offsetBy: 1)
            }
        }
        .padding(.leading, -Brand.Window.dayArrowSize)
    }

    private static let narrowestScale: CGFloat = 0.7

    private func showDay(offsetBy days: Int) {
        withAnimation(
            Brand.Motion.animation(
                Brand.Motion.dayChange, Brand.Motion.Reduced.dayChange, reduceMotion: reduceMotion)
        ) {
            model.showDay(offsetBy: days)
        }
    }

    private func arrow(
        _ label: String, _ symbol: String, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(label, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(Brand.Font.pageTitle)
            .foregroundStyle(Brand.Color.textSecondary)
            .frame(width: Brand.Window.dayArrowSize, height: Brand.Window.dayArrowSize)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : Brand.Window.disabledArrowOpacity)
            .disabled(!enabled)
            .accessibilityIdentifier(label == "Next day" ? "takes.nextDay" : "takes.previousDay")
    }
}
