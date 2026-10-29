import SwiftUI

/// The panel's root view: the card at the bottom centre of a window sized for the largest card,
/// with room for the shadow around it, so the window never resizes while the card grows. The
/// growth animations sit here, above the centring, so the card grows from its centre and its
/// bottom edge instead of jumping to its final place and growing from a corner.
struct PreviewRoot: View {
    let model: PreviewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PreviewView(model: model)
            .padding(PreviewPanel.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(
                reduceMotion ? Brand.Motion.Reduced.trace : Brand.Motion.trace,
                value: model.levels.count
            )
            .animation(
                Brand.Motion.animation(
                    Brand.Motion.stateSwap, Brand.Motion.Reduced.stateSwap,
                    reduceMotion: reduceMotion),
                value: model.caption
            )
            .animation(grow, value: model.isCard)
            .animation(grow, value: model.textHeight)
    }

    private var grow: Animation {
        Brand.Motion.animation(
            Brand.Motion.panelGrow, Brand.Motion.Reduced.panelGrow, reduceMotion: reduceMotion)
    }
}
