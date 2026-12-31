import SwiftUI

// ADR 0011 D203
struct DictionaryHeaderLayout: Layout {
    private static let gap = Brand.Spacing.sm
    private static let titleGap = Brand.Spacing.lg
    private static let rowGap = Brand.Spacing.md
    private static let fullSearch = Brand.Window.searchFieldWidth
    private static let narrowSearch = Brand.Window.searchFieldNarrowWidth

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
        let width = width ?? fixed + Self.fullSearch
        func searchHeight(_ searchWidth: CGFloat) -> CGFloat {
            subviews[2].sizeThatFits(ProposedViewSize(width: searchWidth, height: nil)).height
        }
        if width >= fixed + Self.narrowSearch {
            let searchWidth =
                width >= fixed + Self.fullSearch ? Self.fullSearch : Self.narrowSearch
            let search = CGSize(width: searchWidth, height: searchHeight(searchWidth))
            let height = max(title.height, menus.height, search.height, add.height)
            let addX = width - add.width
            let searchX = addX - Self.gap - search.width
            func onFloor(_ size: CGSize, x: CGFloat) -> CGRect {
                CGRect(origin: CGPoint(x: x, y: height - size.height), size: size)
            }
            return (
                CGSize(width: width, height: height),
                [
                    onFloor(title, x: 0), onFloor(menus, x: searchX - Self.gap - menus.width),
                    onFloor(search, x: searchX), onFloor(add, x: addX),
                ]
            )
        }
        let stacked = max(width, title.width, menus.width + 2 * Self.gap + add.width)
        let searchWidth = stacked - menus.width - 2 * Self.gap - add.width
        let search = CGSize(width: searchWidth, height: searchHeight(searchWidth))
        let rowHeight = max(menus.height, search.height, add.height)
        let rowY = title.height + Self.rowGap
        func centered(_ size: CGSize, x: CGFloat) -> CGRect {
            CGRect(origin: CGPoint(x: x, y: rowY + (rowHeight - size.height) / 2), size: size)
        }
        return (
            CGSize(width: stacked, height: rowY + rowHeight),
            [
                CGRect(origin: .zero, size: title), centered(menus, x: 0),
                centered(search, x: menus.width + Self.gap), centered(add, x: stacked - add.width),
            ]
        )
    }
}
