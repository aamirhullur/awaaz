import SwiftUI

// ADR 0011 D135
// ADR 0011 D203
struct SearchHeaderLayout: Layout {
    private static let gap = Brand.Spacing.sm
    private static let titleGap = Brand.Spacing.lg
    private static let rowGap = Brand.Spacing.md
    private static let narrowSearch = Brand.Window.searchFieldNarrowWidth

    let fullSearch: CGFloat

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
        guard subviews.count >= 3 else { return (.zero, []) }
        let title = subviews[0].sizeThatFits(.unspecified)
        let menus = subviews[1].sizeThatFits(.unspecified)
        let add = subviews.dropFirst(3).first?.sizeThatFits(.unspecified)
        let addRoom = add.map { $0.width + Self.gap } ?? 0
        let fixed = title.width + Self.titleGap + menus.width + Self.gap + addRoom
        let width = width ?? fixed + fullSearch
        func searchSize(_ width: CGFloat) -> CGSize {
            let proposal = ProposedViewSize(width: width, height: nil)
            return CGSize(width: width, height: subviews[2].sizeThatFits(proposal).height)
        }
        if width >= fixed + Self.narrowSearch {
            let search = searchSize(width >= fixed + fullSearch ? fullSearch : Self.narrowSearch)
            let height = max(title.height, menus.height, search.height, add?.height ?? 0)
            let searchX = width - addRoom - search.width
            func onFloor(_ size: CGSize, x: CGFloat) -> CGRect {
                CGRect(origin: CGPoint(x: x, y: height - size.height), size: size)
            }
            var frames = [
                onFloor(title, x: 0), onFloor(menus, x: searchX - Self.gap - menus.width),
                onFloor(search, x: searchX),
            ]
            if let add { frames.append(onFloor(add, x: width - add.width)) }
            return (CGSize(width: width, height: height), frames)
        }
        // ADR 0011 D423
        let top =
            title.width > width
            ? subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)) : title
        let secondRow = add == nil ? 0 : menus.width + Self.gap + addRoom
        let stacked = max(width, top.width, secondRow)
        let search = searchSize(max(stacked - menus.width - Self.gap - addRoom, 0))
        let rowHeight = max(menus.height, search.height, add?.height ?? 0)
        let rowY = top.height + Self.rowGap
        func centered(_ size: CGSize, x: CGFloat) -> CGRect {
            CGRect(origin: CGPoint(x: x, y: rowY + (rowHeight - size.height) / 2), size: size)
        }
        var frames = [
            CGRect(origin: .zero, size: top), centered(menus, x: 0),
            centered(search, x: menus.width + Self.gap),
        ]
        if let add { frames.append(centered(add, x: stacked - add.width)) }
        return (CGSize(width: stacked, height: rowY + rowHeight), frames)
    }
}
