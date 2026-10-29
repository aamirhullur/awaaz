import SwiftUI

/// The trace and the caret: the take's last 3.2 s of level as one 1.5 pt line, newest at the
/// right beside the caret, scrolling and springing from the display clock while `isRunning`.
struct TraceView: View {
    let levels: LevelHistory
    let style: TraceStyle
    /// The slot's width: as wide as the line in the pill, the full 40 pt in the card.
    let slotWidth: CGFloat
    /// Whether the clock runs; the panel stops it once it has gone.
    let isRunning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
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

    /// The caret blinks in the writing color at the system rate while the writer runs, and is
    /// solid otherwise and under reduced motion.
    private func isCaretOn(at now: Date) -> Bool {
        guard style == .draining, !reduceMotion else { return true }
        return Int(now.timeIntervalSinceReferenceDate / Brand.Timing.caretBlink.seconds) % 2 == 0
    }
}
