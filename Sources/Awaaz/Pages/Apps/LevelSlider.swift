import AwaazCore
import SwiftUI

/// The rewrite level as a three stop slider: a track that fills in the writing blue up to the
/// knob, and the stops' names under it, each one a click target, as the mockup draws it. Arrow
/// keys and VoiceOver step it as an adjustable control.
struct LevelSlider: View {
    @Binding var level: AppProfile.RewriteLevel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let levels = AppProfile.RewriteLevel.allCases

    var body: some View {
        VStack(spacing: Brand.Spacing.xs) {
            track
            stops
        }
        .animation(
            reduceMotion ? Brand.Motion.Reduced.stepChange : Brand.Motion.stepChange, value: level
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Edits")
        .accessibilityIdentifier("apps.level")
        .accessibilityValue(level.title)
        .accessibilityHint(level.detail)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(by: 1)
            case .decrement: step(by: -1)
            @unknown default: break
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .right, .up: step(by: 1)
            case .left, .down: step(by: -1)
            @unknown default: break
            }
        }
    }

    private var index: Int {
        levels.firstIndex(of: level) ?? 0
    }

    /// The track, its fill and the knob; a click or drag anywhere on it moves to the nearest stop.
    private var track: some View {
        GeometryReader { proxy in
            let inset = Brand.Window.levelKnobSize / 2
            let span = max(proxy.size.width - inset * 2, 0)
            let x = inset + span * CGFloat(index) / CGFloat(levels.count - 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Brand.Color.separator)
                    .frame(height: Brand.Window.levelTrackHeight)
                    .padding(.horizontal, inset)
                Capsule()
                    .fill(Brand.Color.writing)
                    .frame(width: x - inset, height: Brand.Window.levelTrackHeight)
                    .padding(.leading, inset)
                Circle()
                    .fill(Brand.Color.levelKnob)
                    .shadow(
                        color: .black.opacity(Brand.Window.levelKnobShadowOpacity),
                        radius: Brand.Window.levelKnobShadowRadius,
                        y: Brand.Window.levelKnobShadowOffset
                    )
                    .overlay(
                        Circle().strokeBorder(
                            Brand.Color.separator, lineWidth: Brand.Window.levelKnobEdgeWidth)
                    )
                    .frame(width: Brand.Window.levelKnobSize, height: Brand.Window.levelKnobSize)
                    .offset(x: x - inset)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    let fraction = span > 0 ? (drag.location.x - inset) / span : 0
                    let nearest = Int((fraction * CGFloat(levels.count - 1)).rounded())
                    select(levels[min(max(nearest, 0), levels.count - 1)])
                })
        }
        .frame(height: Brand.Window.levelKnobSize + Brand.Spacing.xs)
    }

    /// The stops' names: the first under the left end, the last under the right, the middle
    /// centred.
    private var stops: some View {
        HStack(spacing: 0) {
            ForEach(Array(levels.enumerated()), id: \.element) { position, stop in
                Button {
                    select(stop)
                } label: {
                    Text(stop.title)
                        .font(stop == level ? Brand.Font.settingsEmphasis : Brand.Font.settingsBody)
                        .foregroundStyle(
                            stop == level ? Brand.Color.textPrimary : Brand.Color.textSecondary
                        )
                        .frame(maxWidth: .infinity, alignment: alignment(at: position))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(stop.detail)
            }
        }
    }

    private func alignment(at position: Int) -> Alignment {
        switch position {
        case 0: .leading
        case levels.count - 1: .trailing
        default: .center
        }
    }

    private func step(by offset: Int) {
        let next = index + offset
        guard levels.indices.contains(next) else { return }
        select(levels[next])
    }

    /// Saves only a real change, so a drag along one stop does not write the profile again.
    private func select(_ stop: AppProfile.RewriteLevel) {
        guard stop != level else { return }
        level = stop
    }
}
