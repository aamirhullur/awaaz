import AppKit
import QuartzCore
import SwiftUI

// ADR 0011 D442
struct TraceLine: NSViewRepresentable {
    let levels: LevelHistory
    let color: Color
    let springs: Bool
    let slotWidth: CGFloat
    @Environment(\.benchGlide) private var benchGlide

    func makeNSView(context: Context) -> TraceLineView { TraceLineView() }

    func updateNSView(_ view: TraceLineView, context: Context) {
        view.slotWidth = slotWidth
        view.smooth(!BenchSwitch.shared.plain)
        view.handOver = benchGlide ?? TraceLineView.handOver
        view.show(
            levels, color: color.resolve(in: context.environment).cgColor, springs: springs)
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
    private var runs: [(key: String, begins: CFTimeInterval)] = []
    private var count = 0
    var handOver = TraceLineView.handOver

    var slotWidth: CGFloat = 0 {
        didSet { if slotWidth != oldValue { still { place() } } }
    }

    // ADR 0011 D442
    var scale: CGFloat = 1 {
        didSet {
            still {
                line.rasterizationScale = 2 * scale
                place()
            }
        }
    }

    func smooth(_ on: Bool) { if line.shouldRasterize != on { line.shouldRasterize = on } }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clip.masksToBounds = true
        clip.anchorPoint = .zero
        line.anchorPoint = .zero
        line.fillColor = nil
        line.shouldRasterize = true
        line.rasterizationScale = 2 * scale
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
        if let scale = window?.backingScaleFactor { self.scale = scale }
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
            let now = line.convertTime(clock, from: nil)
            while runs.count > 1, runs[1].begins <= now {
                line.removeAnimation(forKey: runs.removeFirst().key)
            }
            let rests = glide.duration == 0
            let animation = CAKeyframeAnimation(keyPath: #keyPath(CAShapeLayer.path))
            animation.values = rests ? paths + paths : paths
            animation.keyTimes =
                rests ? [0, 1] : glide.moments.map { NSNumber(value: $0 / glide.duration) }
            animation.duration = rests ? 0.001 : glide.duration
            animation.beginTime = now + handOver
            animation.fillMode = runs.isEmpty ? .both : .forwards
            animation.isRemovedOnCompletion = false
            count += 1
            runs.append((key: "glide \(count)", begins: animation.beginTime))
            line.add(animation, forKey: runs[runs.count - 1].key)
        }
    }

    // ADR 0011 D442
    static let handOver = 0.034

    private func place() {
        let width = (slotWidth * scale).rounded() / scale
        clip.frame = CGRect(
            x: bounds.width - width, y: -1, width: width, height: bounds.height + 2)
        line.position = CGPoint(x: width, y: 1)
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
