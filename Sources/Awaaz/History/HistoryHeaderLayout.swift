import SwiftUI

// ADR 0011 D135
struct HistoryHeaderLayout: Layout {
    private static let gap = Brand.Spacing.sm
    private static let dayGap = Brand.Spacing.lg
    private static let rowGap = Brand.Spacing.md
    private static let fullSearch = Brand.Journal.searchWidth
    private static let narrowSearch = Brand.Journal.searchNarrowWidth

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        arrangement(for: proposal.width, subviews).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let arrangement = arrangement(for: bounds.width, subviews)
        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrangement(
        for width: CGFloat?, _ subviews: Subviews
    ) -> (size: CGSize, frames: [CGRect]) {
        guard subviews.count == 3 else { return (.zero, []) }
        let day = subviews[0].sizeThatFits(.unspecified)
        let filter = subviews[1].sizeThatFits(.unspecified)
        let fixed = day.width + Self.dayGap + filter.width + Self.gap
        let width = width ?? fixed + Self.fullSearch
        func searchHeight(_ searchWidth: CGFloat) -> CGFloat {
            subviews[2].sizeThatFits(ProposedViewSize(width: searchWidth, height: nil)).height
        }
        if width >= fixed + Self.narrowSearch {
            let searchWidth =
                width >= fixed + Self.fullSearch
                ? Self.fullSearch : Self.narrowSearch
            let search = CGSize(width: searchWidth, height: searchHeight(searchWidth))
            let height = max(day.height, filter.height, search.height)
            let searchX = width - search.width
            return (
                CGSize(width: width, height: height),
                [
                    CGRect(origin: CGPoint(x: 0, y: height - day.height), size: day),
                    CGRect(
                        origin: CGPoint(
                            x: searchX - Self.gap - filter.width, y: height - filter.height),
                        size: filter),
                    CGRect(origin: CGPoint(x: searchX, y: height - search.height), size: search),
                ]
            )
        }
        // ADR 0011 D423
        let day =
            day.width > width
            ? subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)) : day
        let stacked = max(width, day.width)
        let searchWidth = max(stacked - filter.width - Self.gap, 0)
        let search = CGSize(width: searchWidth, height: searchHeight(searchWidth))
        let rowHeight = max(filter.height, search.height)
        let rowY = day.height + Self.rowGap
        return (
            CGSize(width: stacked, height: rowY + rowHeight),
            [
                CGRect(origin: .zero, size: day),
                CGRect(
                    origin: CGPoint(x: 0, y: rowY + (rowHeight - filter.height) / 2), size: filter),
                CGRect(
                    origin: CGPoint(
                        x: filter.width + Self.gap, y: rowY + (rowHeight - search.height) / 2),
                    size: search),
            ]
        )
    }
}
