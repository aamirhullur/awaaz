import SwiftUI

// ADR 0011 D203
struct DictionaryHeaderLayout: Layout {
    private static let gap = Brand.Spacing.sm
    private static let titleGap = Brand.Spacing.lg
    private static let rowGap = Brand.Spacing.md
    let fullSearch: CGFloat
    let narrowSearch: CGFloat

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
        guard subviews.count == 4 else { return (.zero, []) }
        let title = subviews[0].sizeThatFits(.unspecified)
        let menus = subviews[1].sizeThatFits(.unspecified)
        let add = subviews[3].sizeThatFits(.unspecified)
        let fixed = title.width + Self.titleGap + menus.width + 2 * Self.gap + add.width
        let width = width ?? fixed + fullSearch
        func searchHeight(_ searchWidth: CGFloat) -> CGFloat {
            subviews[2].sizeThatFits(ProposedViewSize(width: searchWidth, height: nil)).height
        }
        if width >= fixed + narrowSearch {
            let searchWidth =
                width >= fixed + fullSearch
                ? fullSearch : narrowSearch
            let search = CGSize(width: searchWidth, height: searchHeight(searchWidth))
            let height = max(title.height, menus.height, search.height, add.height)
            let addX = width - add.width
            let searchX = addX - Self.gap - search.width
            return (
                CGSize(width: width, height: height),
                [
                    CGRect(origin: CGPoint(x: 0, y: height - title.height), size: title),
                    CGRect(
                        origin: CGPoint(
                            x: searchX - Self.gap - menus.width, y: height - menus.height),
                        size: menus),
                    CGRect(origin: CGPoint(x: searchX, y: height - search.height), size: search),
                    CGRect(origin: CGPoint(x: addX, y: height - add.height), size: add),
                ]
            )
        }
        let stacked = max(width, title.width, menus.width + 2 * Self.gap + add.width)
        let searchWidth = stacked - menus.width - 2 * Self.gap - add.width
        let search = CGSize(width: searchWidth, height: searchHeight(searchWidth))
        let rowHeight = max(menus.height, search.height, add.height)
        let rowY = title.height + Self.rowGap
        func centered(_ height: CGFloat) -> CGFloat {
            rowY + (rowHeight - height) / 2
        }
        return (
            CGSize(width: stacked, height: rowY + rowHeight),
            [
                CGRect(origin: .zero, size: title),
                CGRect(origin: CGPoint(x: 0, y: centered(menus.height)), size: menus),
                CGRect(
                    origin: CGPoint(x: menus.width + Self.gap, y: centered(search.height)),
                    size: search),
                CGRect(
                    origin: CGPoint(x: stacked - add.width, y: centered(add.height)), size: add),
            ]
        )
    }
}
