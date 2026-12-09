import Foundation
import SwiftUI

// ADR 0011 D275
struct PreviewRoot: View {
    let model: PreviewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let growth = growth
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
            .transaction(value: model.isCard) { $0.panelGrowth = growth }
            .animation(grow, value: model.textHeight)
    }

    private var grow: Animation {
        Brand.Motion.animation(
            Brand.Motion.panelGrow, Brand.Motion.Reduced.panelGrow, reduceMotion: reduceMotion)
    }

    private var growth: Brand.Motion.Growth {
        .panel(opening: model.isCard, reduceMotion: reduceMotion)
    }
}

extension Transaction {
    // ADR 0011 D390
    @Entry var panelGrowth: Brand.Motion.Growth?
}

// ADR 0011 D390
nonisolated final class PanelGrowthProbe: @unchecked Sendable {
    nonisolated struct Sighting: Equatable {
        let axis: Axis
        let animation: Animation?
        let fromGrowth: Bool
    }

    private let lock = NSLock()
    private var seen: [Sighting] = []

    func saw(_ axis: Axis, _ animation: Animation?, fromGrowth: Bool) {
        let sighting = Sighting(axis: axis, animation: animation, fromGrowth: fromGrowth)
        lock.withLock { seen.append(sighting) }
    }

    var sightings: [Sighting] {
        lock.withLock { seen }
    }

    func forget() {
        lock.withLock { seen.removeAll() }
    }
}

extension EnvironmentValues {
    // ADR 0011 D390
    @Entry var panelGrowthProbe: PanelGrowthProbe? = nil
}
