import SwiftUI

/// `[indicator][6 pt][caption][spacer][hint or Done]`, 32 pt tall with its content centred. Laid
/// out at the card's width even in the pill, where the panel clips everything right of the
/// caption; a carried take's row ends at the pill's edge instead. The caption, indicator, hint and
/// Done swap with Brand.Motion.rowSwap, the old one gone before the new one reads.
struct PreviewCaptionRow: View {
    let model: PreviewModel
    let slotWidth: CGFloat
    let isRunning: Bool
    /// The row's width, for the hint's share of it.
    let rowWidth: CGFloat
    /// The hint fades in only once the card has grown.
    let showsHint: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: Brand.Panel.indicatorGap) {
                ZStack(alignment: .leading) {
                    PreviewIndicatorView(
                        indicator: model.shownPhase.indicator, levels: model.levels,
                        carryStartedAt: model.carryStartedAt, slotWidth: slotWidth,
                        isRunning: isRunning
                    )
                    .layoutProbe("indicator")
                }
                ZStack(alignment: .leading) {
                    Text(model.caption)
                        .font(Brand.Font.panelCaption)
                        .tracking(Brand.Font.Tracking.panelCaption)
                        .foregroundStyle(captionColor)
                        .lineLimit(1)
                        .fixedSize()
                        .layoutProbe("caption")
                        .accessibilityIdentifier("pill.caption")
                        .id(model.caption)
                        .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
                }
            }
            Spacer(minLength: Brand.Spacing.sm)
            if model.shownPhase.isCarrying {
                CarryActions(model: model)
                    .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
            } else {
                Text(model.hint)
                    .font(Brand.Font.panelHint)
                    .tracking(Brand.Font.Tracking.panelCaption)
                    .foregroundStyle(hintColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutProbe("hint", drawn: showsHint && !model.hint.isEmpty)
                    .frame(
                        maxWidth: rowWidth * Brand.Panel.hintMaxWidthFraction, alignment: .trailing
                    )
                    .accessibilityIdentifier("pill.hint")
                    .opacity(showsHint && !model.hint.isEmpty ? 1 : 0)
                    .animation(Brand.Motion.hintReveal, value: showsHint && !model.hint.isEmpty)
                    .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
            }
        }
        .frame(height: Brand.Panel.captionRowHeight)
        .animation(
            Brand.Motion.animation(
                Brand.Motion.stateSwap, Brand.Motion.Reduced.stateSwap, reduceMotion: reduceMotion),
            value: model.shownPhase
        )
    }

    private var captionColor: Color {
        switch model.shownPhase {
        case .error: Brand.Color.danger
        case .carryMissed: Brand.Color.accent
        case .nothingHeard: hintColor
        default: Brand.Color.textSecondary
        }
    }

    private var hintColor: Color {
        contrast == .increased ? Brand.Color.textSecondary : Brand.Color.textTertiary
    }
}
