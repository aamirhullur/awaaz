import CoreGraphics

// ADR 0011 D111
nonisolated struct FixBarPlacement: Equatable {
    enum Edge: Equatable {
        case above
        case below
    }

    let frame: CGRect
    let edge: Edge
    let arrowX: CGFloat

    // ADR 0011 D112
    init(
        selection: CGRect, size: CGSize, bounds: CGRect, gap: CGFloat, margin: CGFloat,
        arrowInset: CGFloat
    ) {
        let leading = bounds.minX + margin
        let trailing = bounds.maxX - margin - size.width
        let x = max(leading, min(selection.midX - size.width / 2, trailing))
        let above = selection.minY - gap - size.height
        edge = above >= bounds.minY ? .above : .below
        let y = edge == .above ? above : selection.maxY + gap
        frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        let inset = min(arrowInset, size.width / 2)
        arrowX = max(inset, min(selection.midX - x, size.width - inset))
    }
}
