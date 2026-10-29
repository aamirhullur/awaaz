import SwiftUI

/// The caption row's leading slot: the trace, or a 14 pt symbol for the outcome states, swapped
/// with a 4 pt rise and a fade.
struct PreviewIndicatorView: View {
    let indicator: PreviewIndicator
    let levels: LevelHistory
    let slotWidth: CGFloat
    let isRunning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch indicator {
        case .trace(let style):
            TraceView(levels: levels, style: style, slotWidth: slotWidth, isRunning: isRunning)
                .transition(swap)
        case .inserted:
            symbol(Brand.Symbol.granted, Brand.Color.onAccent, Brand.Color.success)
        case .clipboard:
            symbol(Brand.Symbol.clipboard, Brand.Color.textSecondary, Brand.Color.textSecondary)
        case .error:
            symbol(Brand.Symbol.error, Brand.Color.onAccent, Brand.Color.danger)
        }
    }

    private var swap: AnyTransition {
        reduceMotion ? .opacity : .offset(y: Brand.Spacing.xs).combined(with: .opacity)
    }

    private func symbol(_ name: String, _ primary: Color, _ secondary: Color) -> some View {
        Image(systemName: name)
            .symbolRenderingMode(.palette)
            .foregroundStyle(primary, secondary)
            .font(.system(size: Brand.Panel.indicatorSymbolSize))
            .frame(width: Brand.Panel.indicatorSymbolSize, height: Brand.Panel.indicatorSymbolSize)
            .transition(swap)
    }
}
