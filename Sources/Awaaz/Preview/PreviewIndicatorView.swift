import SwiftUI

struct PreviewIndicatorView: View {
    let indicator: PreviewIndicator
    let levels: LevelHistory
    let carryStartedAt: Date?
    let slotWidth: CGFloat
    let isRunning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch indicator {
        case .trace(let style):
            TraceView(levels: levels, style: style, slotWidth: slotWidth, isRunning: isRunning)
                .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
        case .inserted:
            symbol(Brand.Symbol.granted, Brand.Color.onAccent, Brand.Color.success)
        case .clipboard:
            symbol(Brand.Symbol.clipboard, Brand.Color.textSecondary, Brand.Color.textSecondary)
        case .countdown:
            CarryCountdown(
                start: carryStartedAt ?? .now, duration: PreviewPhase.carryDuration.seconds
            )
            .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
        case .error:
            symbol(Brand.Symbol.error, Brand.Color.onAccent, Brand.Color.danger)
        }
    }

    private func symbol(_ name: String, _ primary: Color, _ secondary: Color) -> some View {
        PreviewSymbol(name: name, primary: primary, secondary: secondary)
            .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
    }
}

struct PreviewSymbol: View {
    let name: String
    let primary: Color
    let secondary: Color

    var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(.palette)
            .foregroundStyle(primary, secondary)
            .font(.system(size: Brand.Panel.indicatorSymbolSize))
            .frame(width: Brand.Panel.indicatorSymbolSize, height: Brand.Panel.indicatorSymbolSize)
    }
}

// ADR 0011 D233
struct CarryCountdown: View {
    let start: Date
    let duration: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: start, by: reduceMotion ? 1 : 1.0 / 30)) { context in
            let left = min(1, max(0, 1 - context.date.timeIntervalSince(start) / duration))
            ZStack {
                Circle()
                    .stroke(Brand.Color.separator, lineWidth: Self.lineWidth)
                Circle()
                    .trim(from: 0, to: left)
                    .stroke(
                        Brand.Color.textSecondary,
                        style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Brand.Color.textSecondary)
                    .frame(width: 5, height: 6)
            }
            .padding(Self.lineWidth / 2)
        }
        .frame(width: Brand.Panel.indicatorSymbolSize, height: Brand.Panel.indicatorSymbolSize)
        .accessibilityHidden(true)
    }

    private static let lineWidth: CGFloat = 1.5
}
