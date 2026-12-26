import Observation
import SwiftUI

@Observable
final class FixBarModel {
    var isShown = false
    var isPressed = false
    var edge = FixBarPlacement.Edge.above
    var arrowX: CGFloat = Brand.FixBar.arrowInset
}

// ADR 0011 D113
struct FixBarView: View {
    let model: FixBarModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let _ = BenchCount.hit("FixBarView")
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

    // ADR 0011 D114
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

    private var tip: UnitPoint {
        UnitPoint(
            x: barWidth > 0 ? model.arrowX / barWidth : 0.5, y: model.edge == .above ? 1 : 0)
    }
}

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
        // ADR 0011 D115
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
