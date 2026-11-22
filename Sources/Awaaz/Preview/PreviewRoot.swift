import SwiftUI

// ADR 0011 D275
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
