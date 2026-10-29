import CoreGraphics

/// Where the Fix bar sits over a selection, in a space whose y grows downward (the text view's):
/// centred on the selection just above it, its arrow pointing down at the words, or just below
/// with the arrow pointing up when there is no room above; kept inside the pane's width, the
/// arrow still on the selection's centre.
nonisolated struct FixBarPlacement: Equatable {
    /// Which side of the selection the bar is on.
    enum Edge: Equatable {
        case above
        case below
    }

    /// The bar with its arrow.
    let frame: CGRect
    let edge: Edge
    /// The arrow tip's distance from the frame's leading edge.
    let arrowX: CGFloat

    /// - Parameters:
    ///   - selection: The selected words' rectangle.
    ///   - size: The bar with its arrow.
    ///   - bounds: What the pane shows; the bar stays inside its top and its width.
    ///   - gap: Between the arrow's tip and the selection, so the words stay uncovered.
    ///   - margin: Kept from the pane's sides.
    ///   - arrowInset: The least distance of the arrow tip from either end of the bar, so the
    ///     arrow stays on the straight part of the pill.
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
