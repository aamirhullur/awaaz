import SwiftUI

/// The day as one voice: a hairline from the trace's first hour to the now caret, and every take
/// drawn on it as its own burst, the take's fingerprint at its time, as wide and as tall as the
/// take was long. A take that did not land is dashed in warning; the picked one is drawn in
/// accent. Clicking a burst picks its take, or lets it go.
struct TodayDayTrace: View {
    let summary: TodaySummary
    let highlighted: HistoryRow.ID?
    /// A burst was clicked.
    let pick: (HistoryRow.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Today.hoursGap) {
            GeometryReader { proxy in
                trace(width: proxy.size.width)
            }
            .frame(height: Brand.Today.traceHeight)
            GeometryReader { proxy in
                hours(width: proxy.size.width)
            }
            .frame(height: Brand.Font.Leading.panelCaption)
        }
    }

    private func trace(width: CGFloat) -> some View {
        let span = summary.span
        let nowX = span.fraction(of: span.now) * width
        let baseline = Brand.Today.traceBaseline
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: baseline))
                path.addLine(to: CGPoint(x: max(0, nowX - Brand.Today.nowCaretGap), y: baseline))
            }
            .stroke(Brand.Color.separator, lineWidth: 1)
            // Oldest first, so a newer burst draws over an older one it overlaps.
            ForEach(summary.takes.reversed()) { row in
                burst(row, width: width)
            }
            RoundedRectangle(cornerRadius: Brand.Panel.caretRadius, style: .continuous)
                .fill(Brand.Color.textPrimary)
                .frame(
                    width: Brand.Today.nowCaretSize.width,
                    height: Brand.Today.nowCaretSize.height
                )
                .position(
                    x: min(nowX + Brand.Today.nowCaretSize.width / 2, width), y: baseline
                )
                .accessibilityHidden(true)
        }
        .frame(width: width, height: Brand.Today.traceHeight)
    }

    private func burst(_ row: HistoryRow, width: CGFloat) -> some View {
        let size = Self.burstSize(row)
        let isPicked = row.id == highlighted
        let color =
            row.didNotLand
            ? Brand.Color.missed : isPicked ? Brand.Color.accent : Brand.Color.listening
        let style = StrokeStyle(
            lineWidth: isPicked ? Brand.Today.burstHighlightStroke : Brand.Panel.traceStroke,
            lineCap: .round, lineJoin: .round, dash: !row.didNotLand ? [] : Brand.Today.burstDash)
        let levels = row.levels
        let center = min(
            max(summary.span.fraction(of: row.startedAt) * width, size.width / 2),
            width - size.width / 2)
        return Canvas { context, canvasSize in
            context.stroke(
                TracePath.fingerprint(levels, in: canvasSize), with: .color(color), style: style)
        }
        .frame(width: size.width, height: size.height)
        .padding(Brand.Today.burstHitSlop)
        .contentShape(Rectangle())
        .onTapGesture { pick(row.id) }
        .position(x: center, y: Self.burstTop(height: size.height) + size.height / 2)
        .accessibilityElement()
        .accessibilityLabel(
            "Take at \(row.time), \(row.appLabel)\(!row.didNotLand ? "" : ", did not land")"
        )
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("today.trace.burst")
        .accessibilityAction { pick(row.id) }
    }

    /// The hour labels, `9 AM` to `1 AM`, kept inside the trace at its two ends.
    private func hours(width: CGFloat) -> some View {
        let span = summary.span
        let half = Brand.Today.hourLabelHalfWidth
        return ZStack(alignment: .topLeading) {
            ForEach(span.marks, id: \.self) { mark in
                Text(mark.formatted(.dateTime.hour()))
                    .fixedSize()
                    .position(
                        x: min(max(span.fraction(of: mark) * width, half), width - half),
                        y: Brand.Font.Leading.panelCaption / 2)
            }
        }
        .frame(width: width, height: Brand.Font.Leading.panelCaption)
        .font(Brand.Today.hours)
        .foregroundStyle(Brand.Color.textTertiary)
        .accessibilityHidden(true)
    }

    /// A burst's slot: as wide and as tall as its take was long, within the trace's bounds.
    static func burstSize(_ row: HistoryRow) -> CGSize {
        let seconds = CGFloat(row.duration.seconds)
        return CGSize(
            width: min(
                max(Brand.Today.burstMinWidth, seconds * Brand.Today.burstPointsPerSecond),
                Brand.Today.burstMaxWidth),
            height: min(
                Brand.Today.burstMinHeight + seconds * Brand.Today.burstHeightPerSecond,
                Brand.Today.burstMaxHeight))
    }

    /// Where a burst's slot starts, so its silence lies on the line and its sound rises above.
    static func burstTop(height: CGFloat) -> CGFloat {
        let silence = TracePath.y(for: LevelHistory.silence, slotHeight: height)
        return Brand.Today.traceBaseline - silence
    }
}
