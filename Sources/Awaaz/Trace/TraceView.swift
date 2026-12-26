import SwiftUI

// ADR 0011 D313
struct TraceView: View {
    let levels: LevelHistory
    let style: TraceStyle
    let slotWidth: CGFloat
    let isRunning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.benchGlide) private var benchGlide
    @Environment(\.benchClocked) private var benchClocked

    var body: some View {
        if benchGlide != nil || (!benchClocked && BenchSwitch.shared.layer) {
            glided
        } else {
            clocked
        }
    }

    private var clocked: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isRunning)) { timeline in
            HStack(spacing: Brand.Panel.caretGap) {
                trace(at: timeline.date)
                    .frame(width: slotWidth, height: Brand.Panel.traceHeight)
                RoundedRectangle(cornerRadius: Brand.Panel.caretRadius, style: .continuous)
                    .fill(caretColor)
                    .frame(width: Brand.Panel.caretWidth, height: Brand.Panel.traceHeight)
                    .opacity(isCaretOn(at: timeline.date) ? 1 : 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(levels.levelPercent) percent")
    }

    private var glided: some View {
        HStack(spacing: Brand.Panel.caretGap) {
            line
                .frame(width: slotWidth, height: Brand.Panel.traceHeight)
            TimelineView(.animation(minimumInterval: nil, paused: !isBlinking)) { timeline in
                RoundedRectangle(cornerRadius: Brand.Panel.caretRadius, style: .continuous)
                    .fill(caretColor)
                    .opacity(isCaretOn(at: timeline.date) ? 1 : 0)
            }
            .frame(width: Brand.Panel.caretWidth, height: Brand.Panel.traceHeight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(levels.levelPercent) percent")
    }

    @ViewBuilder private var line: some View {
        if isRunning {
            GeometryReader { slot in
                TraceLine(
                    levels: levels, color: lineColor, springs: !reduceMotion,
                    slotWidth: slot.size.width
                )
                .frame(width: Brand.Panel.traceSlotMaxWidth)
                .frame(width: slot.size.width, alignment: .trailing)
            }
            .allowsHitTesting(false)
            .transition(.identity)
        } else {
            still
                .transition(.identity)
        }
    }

    private var still: some View { trace(at: .now) }

    private func trace(at now: Date) -> some View {
        let points = levels.points(at: now, springs: !reduceMotion)
        let color = lineColor
        return Canvas { context, size in
            context.clip(
                to: Path(CGRect(x: 0, y: -1, width: size.width, height: size.height + 2)))
            context.stroke(
                TracePath.trace(points, in: size),
                with: .color(color),
                style: StrokeStyle(
                    lineWidth: Brand.Panel.traceStroke, lineCap: .round, lineJoin: .round))
        }
    }

    private var lineColor: Color {
        switch style {
        case .live: Brand.Color.listening
        case .draining, .resting:
            contrast == .increased ? Brand.Color.textSecondary : Brand.Color.textTertiary
        }
    }

    private var caretColor: Color {
        style == .draining ? Brand.Color.writing : Brand.Color.textPrimary
    }

    private var isBlinking: Bool {
        isRunning && style == .draining && !reduceMotion
    }

    private func isCaretOn(at now: Date) -> Bool {
        guard style == .draining, !reduceMotion else { return true }
        return Int(now.timeIntervalSinceReferenceDate / Brand.Timing.caretBlink.seconds) % 2 == 0
    }
}
