import AppKit
import QuartzCore
import SwiftUI

// ADR 0011 D313
struct TraceView: View {
    let levels: LevelHistory
    let style: TraceStyle
    let slotWidth: CGFloat
    let isRunning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let _ = BenchCount.hit("TraceView")
        Group {
            if BenchSwitch.shared.layer && isRunning && style == .live {
                HStack(spacing: Brand.Panel.caretGap) {
                    LayerTrace(levels: levels, color: lineColor, springs: !reduceMotion)
                        .frame(width: slotWidth, height: Brand.Panel.traceHeight)
                    RoundedRectangle(cornerRadius: Brand.Panel.caretRadius, style: .continuous)
                        .fill(caretColor)
                        .frame(width: Brand.Panel.caretWidth, height: Brand.Panel.traceHeight)
                }
            } else {
                clocked
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(levels.levelPercent) percent")
    }

    private var clocked: some View {
        TimelineView(
            .animation(minimumInterval: nil, paused: !isRunning || BenchSwitch.shared.floor)
        ) { timeline in
            HStack(spacing: Brand.Panel.caretGap) {
                trace(at: timeline.date)
                    .frame(width: slotWidth, height: Brand.Panel.traceHeight)
                RoundedRectangle(cornerRadius: Brand.Panel.caretRadius, style: .continuous)
                    .fill(caretColor)
                    .frame(width: Brand.Panel.caretWidth, height: Brand.Panel.traceHeight)
                    .opacity(isCaretOn(at: timeline.date) ? 1 : 0)
            }
        }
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

    private func isCaretOn(at now: Date) -> Bool {
        guard style == .draining, !reduceMotion else { return true }
        return Int(now.timeIntervalSinceReferenceDate / Brand.Timing.caretBlink.seconds) % 2 == 0
    }
}

private struct LayerTrace: NSViewRepresentable {
    let levels: LevelHistory
    let color: Color
    let springs: Bool

    func makeNSView(context: Context) -> TraceLayerView { TraceLayerView() }

    func updateNSView(_ view: TraceLayerView, context: Context) {
        view.show(levels, color: NSColor(color), springs: springs)
    }
}

private final class TraceLayerView: NSView {
    private let clip = CALayer()
    private let line = CAShapeLayer()
    private var shown: LevelHistory?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clip.masksToBounds = true
        line.fillColor = nil
        line.lineWidth = Brand.Panel.traceStroke
        line.lineCap = .round
        line.lineJoin = .round
        clip.addSublayer(line)
        layer?.addSublayer(clip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ levels: LevelHistory, color: NSColor, springs: Bool) {
        guard levels != shown else { return }
        shown = levels
        let now = Date.now
        let width = bounds.width > 0 ? bounds.width : Brand.Panel.traceSlotMaxWidth
        let size = CGSize(width: width, height: Brand.Panel.traceHeight)
        let end = now.addingTimeInterval(LevelHistory.bucketSeconds)
        let from = TracePath.trace(levels.points(at: now, springs: springs), in: size).cgPath
        let to = TracePath.trace(levels.points(at: end, springs: springs), in: size).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clip.frame = CGRect(x: 0, y: -1, width: size.width, height: size.height + 2)
        line.frame = CGRect(origin: CGPoint(x: 0, y: 1), size: size)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            line.strokeColor = color.cgColor
        }
        line.contentsScale = window?.backingScaleFactor ?? 2
        line.path = to
        let slide = CABasicAnimation(keyPath: "path")
        slide.fromValue = from
        slide.toValue = to
        slide.duration = LevelHistory.bucketSeconds
        slide.timingFunction = CAMediaTimingFunction(name: .linear)
        line.add(slide, forKey: "slide")
        CATransaction.commit()
    }
}
