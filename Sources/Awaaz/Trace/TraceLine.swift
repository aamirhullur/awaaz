import AppKit
import QuartzCore
import SwiftUI

// ADR 0011 D442
struct TraceLine: NSViewRepresentable {
    let levels: LevelHistory
    let color: Color
    let springs: Bool

    func makeNSView(context: Context) -> TraceLineView { TraceLineView() }

    func updateNSView(_ view: TraceLineView, context: Context) {
        view.show(
            levels, color: color.resolve(in: context.environment).cgColor, springs: springs)
    }

    // ADR 0011 D442
    func sizeThatFits(
        _ proposal: ProposedViewSize, nsView: TraceLineView, context: Context
    ) -> CGSize? {
        let size = proposal.replacingUnspecifiedDimensions()
        let scale = context.environment.displayScale
        return CGSize(width: (size.width * scale).rounded(.up) / scale, height: size.height)
    }
}

// ADR 0011 D442
final class TraceLineView: NSView {
    private struct Shown: Equatable {
        let levels: LevelHistory
        let color: CGColor
        let springs: Bool
    }

    private let clip = CALayer()
    private let line = CAShapeLayer()
    private var shown: Shown?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clip.masksToBounds = true
        clip.anchorPoint = .zero
        line.anchorPoint = .zero
        line.fillColor = nil
        line.lineWidth = Brand.Panel.traceStroke
        line.lineCap = .round
        line.lineJoin = .round
        clip.addSublayer(line)
        layer?.addSublayer(clip)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        still { place() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        still { line.contentsScale = window?.backingScaleFactor ?? line.contentsScale }
    }

    func show(
        _ levels: LevelHistory, color: CGColor, springs: Bool, at now: Date = .now,
        clock: CFTimeInterval = CACurrentMediaTime()
    ) {
        let next = Shown(levels: levels, color: color, springs: springs)
        guard next != shown else { return }
        shown = next
        let glide = levels.glide(from: now, springs: springs)
        let size = CGSize(width: 0, height: Brand.Panel.traceHeight)
        let paths = glide.frames.map { TracePath.trace($0, in: size).cgPath }
        still {
            place()
            line.strokeColor = color
            line.path = paths.last
            line.removeAnimation(forKey: Self.glide)
            guard glide.duration > 0 else { return }
            let animation = CAKeyframeAnimation(keyPath: #keyPath(CAShapeLayer.path))
            animation.values = paths
            animation.keyTimes = glide.moments.map { NSNumber(value: $0 / glide.duration) }
            animation.duration = glide.duration
            animation.beginTime = line.convertTime(clock, from: nil)
            animation.fillMode = .backwards
            line.add(animation, forKey: Self.glide)
        }
    }

    private static let glide = "glide"

    private func place() {
        clip.frame = CGRect(x: 0, y: -1, width: bounds.width, height: bounds.height + 2)
        line.position = CGPoint(x: bounds.width, y: 1)
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
