import Observation
import SwiftUI

/// What the Fix bar shows: whether it is up, which side of the words it is on, where its arrow
/// points, and whether it is being pressed.
@Observable
final class FixBarModel {
    var isShown = false
    var isPressed = false
    var edge = FixBarPlacement.Edge.above
    /// The arrow tip's distance from the bar's leading edge.
    var arrowX: CGFloat = Brand.FixBar.arrowInset
}

/// The Fix bar: the pencil and the word Fix in a pill on the panel's surface, with its double
/// keyline and shadows, and an arrow at the selected words. It fades in and out on the fade
/// motion, opacity and a very small scale from the arrow's tip; under Reduce motion the scale is
/// dropped. Laid out inside `Brand.FixBar.shadowMargin` on every side so the shadows are drawn.
struct FixBarView: View {
    let model: FixBarModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        label
            .padding(model.edge == .above ? .bottom : .top, Brand.FixBar.arrowHeight)
            .background { surface }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                barWidth = width
            }
            .animation(Brand.Motion.fade) { content in
                content
                    .opacity(model.isShown ? 1 : 0)
                    .scaleEffect(
                        model.isShown || reduceMotion ? 1 : Brand.FixBar.showScale,
                        anchor: tip)
            }
            .padding(Brand.FixBar.shadowMargin)
            .fixedSize()
    }

    @State private var barWidth: CGFloat = 0

    private var label: some View {
        HStack(spacing: Brand.FixBar.symbolGap) {
            Image(systemName: Brand.Symbol.fix)
                .font(Brand.Font.fixBarSymbol)
                .foregroundStyle(Brand.Color.textSecondary)
            Text("Fix")
                .font(Brand.Font.fixBar)
                .foregroundStyle(Brand.Color.textPrimary)
        }
        .opacity(model.isPressed ? Brand.FixBar.pressedOpacity : 1)
        .padding(.leading, Brand.FixBar.leadingPadding)
        .padding(.trailing, Brand.FixBar.trailingPadding)
        .frame(height: Brand.FixBar.height)
    }

    /// The pill and arrow as one shape: the dark keyline just outside it, the surface, then the
    /// light keyline just inside, each keyline half of a stroke on the edge.
    private var surface: some View {
        let dark = colorScheme == .dark
        let increased = contrast == .increased
        let shape = FixBarShape(edge: model.edge, arrowX: model.arrowX)
        return ZStack {
            shape.stroke(
                Brand.Panel.outerEdge(dark: dark, increasedContrast: increased),
                lineWidth: Brand.Panel.edgeWidth * 2)
            shape.fill(Brand.Color.surfaceElevated)
            shape.stroke(
                Brand.Panel.innerEdge(dark: dark, increasedContrast: increased),
                lineWidth: Brand.Panel.edgeWidth * 2
            )
            .clipShape(shape)
        }
        .compositingGroup()
        .shadow(
            color: .black.opacity(Brand.Panel.contactShadowOpacity(dark: dark)),
            radius: Brand.Panel.contactShadowRadius, y: Brand.Panel.contactShadowOffset
        )
        .shadow(
            color: .black.opacity(Brand.Panel.shadowOpacity(dark: dark)),
            radius: Brand.Panel.shadowRadius, y: Brand.Panel.shadowOffset
        )
    }

    /// The arrow's tip, where the scale is anchored.
    private var tip: UnitPoint {
        UnitPoint(
            x: barWidth > 0 ? model.arrowX / barWidth : 0.5, y: model.edge == .above ? 1 : 0)
    }
}

/// A capsule with a small arrow on its bottom edge, or its top edge when the bar is below the
/// words, its tip `arrowX` from the leading edge.
nonisolated struct FixBarShape: Shape {
    let edge: FixBarPlacement.Edge
    let arrowX: CGFloat

    func path(in rect: CGRect) -> Path {
        let arrowHeight = Brand.FixBar.arrowHeight
        let half = Brand.FixBar.arrowWidth / 2
        let pill = CGRect(
            x: rect.minX, y: edge == .above ? rect.minY : rect.minY + arrowHeight,
            width: rect.width, height: rect.height - arrowHeight)
        let body = Path(roundedRect: pill, cornerRadius: pill.height / 2, style: .continuous)
        let tipX = rect.minX + arrowX
        // The base runs a point into the pill so the two join without a seam.
        let base = edge == .above ? pill.maxY - 1 : pill.minY + 1
        let tipY = edge == .above ? rect.maxY : rect.minY
        let slope = half / arrowHeight
        var arrow = Path()
        arrow.move(to: CGPoint(x: tipX - half - slope, y: base))
        arrow.addLine(to: CGPoint(x: tipX, y: tipY))
        arrow.addLine(to: CGPoint(x: tipX + half + slope, y: base))
        arrow.closeSubpath()
        return body.union(arrow)
    }
}
