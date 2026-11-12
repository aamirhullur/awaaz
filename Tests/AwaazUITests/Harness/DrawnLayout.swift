import AppKit
import SwiftUI

@testable import Awaaz

/// Where the named elements of one render sit, read from their `layoutProbe`s after layout, in
/// the render's points with the origin at the top left: the card and what is drawn on it. A
/// name with a dot is a child of the name before it: `done.esc` is the esc keycap inside Done.
nonisolated struct DrawnLayout: Equatable {
    /// One named element and its frame.
    struct Element: Equatable {
        let name: String
        let frame: CGRect

        /// The element this one is drawn inside by design, from its name.
        var parent: String? {
            name.lastIndex(of: ".").map { String(name[..<$0]) }
        }

        /// Whether `other` is this element's parent, or its parent's parent.
        func isInside(_ other: Element) -> Bool {
            name.hasPrefix(other.name + ".")
        }
    }

    /// The element named `card`, the surface everything else is drawn on.
    let card: CGRect
    let elements: [Element]

    /// The layout of `marks`, or nil when no element is named `card`.
    init?(_ marks: [Element]) {
        guard let card = marks.first(where: { $0.name == "card" }) else { return nil }
        self.card = card.frame
        elements = marks.filter { $0.name != "card" }
    }
}

/// What a drawn layout must hold: no two elements touch, a child stays inside its parent, and
/// every element keeps clear of the card's edge.
nonisolated struct LayoutRules {
    /// Two elements that are meant to sit on each other, named in either order.
    struct Pair: Hashable {
        let names: Set<String>

        init(_ first: String, _ second: String) {
            names = [first, second]
        }
    }

    /// How far each frame is shrunk before two are compared, so frames that only share an edge,
    /// or meet in the half point antialiasing blurs, do not count. Half a point, not the 1 pt a
    /// first draft used: the thinnest element the card ever drew, the 2 pt countdown bar that
    /// ran under Done (2026-11-12), vanishes under a 1 pt inset on both sides.
    static let overlapInset: CGFloat = 0.5

    /// How much short of the clearance an element may be, for frames SwiftUI rounds to the pixel.
    static let rounding: CGFloat = 0.5

    /// The least room between an element and the card's edge. The sides are the card's own
    /// padding, `Brand.Panel.paddingHorizontal`. Top and bottom are 4 pt: the tallest element
    /// in the caption row, Done at 22 pt in the 32 pt row, leaves 5, and anything taller or
    /// lower than that reads as resting on the edge.
    var edge = EdgeInsets(
        top: 4, leading: Brand.Panel.paddingHorizontal, bottom: 4,
        trailing: Brand.Panel.paddingHorizontal)

    /// Elements that sit across the card's edge by design, kept out of the edge check.
    var overhanging: Set<String> = []

    /// Pairs that are meant to stack, kept out of the overlap check. A child and its parent never
    /// need listing here.
    var stacked: Set<Pair> = []

    /// Each way `layout` breaks the rules, in words that name what touched what and where.
    func problems(in layout: DrawnLayout) -> [String] {
        let elements = layout.elements
        var found: [String] = []
        for child in elements {
            guard let parent = child.parent else { continue }
            guard let outer = elements.first(where: { $0.name == parent }) else {
                found.append("\(child.name) has no \(parent) to sit in")
                continue
            }
            let outside = child.frame.insetBy(dx: Self.rounding, dy: Self.rounding)
            if !outer.frame.contains(outside) {
                found.append(
                    "\(child.name) \(Self.points(child.frame)) spills out of \(parent) "
                        + Self.points(outer.frame))
            }
        }
        for (index, first) in elements.enumerated() {
            for second in elements[(index + 1)...] {
                if first.isInside(second) || second.isInside(first)
                    || stacked.contains(Pair(first.name, second.name))
                {
                    continue
                }
                let a = first.frame.insetBy(dx: Self.overlapInset, dy: Self.overlapInset)
                let b = second.frame.insetBy(dx: Self.overlapInset, dy: Self.overlapInset)
                guard a.intersects(b) else { continue }
                found.append(
                    "\(first.name) \(Self.points(first.frame)) and \(second.name) "
                        + "\(Self.points(second.frame)) overlap at "
                        + Self.points(first.frame.intersection(second.frame)))
            }
        }
        for element in elements where !overhanging.contains(element.name) {
            let frame = element.frame
            let card = layout.card
            let gaps: [(String, CGFloat, CGFloat)] = [
                ("top", frame.minY - card.minY, edge.top),
                ("leading", frame.minX - card.minX, edge.leading),
                ("bottom", card.maxY - frame.maxY, edge.bottom),
                ("trailing", card.maxX - frame.maxX, edge.trailing),
            ]
            for (side, gap, least) in gaps where gap < least - Self.rounding {
                found.append(
                    "\(element.name) \(Self.points(frame)) is \(Self.points(gap)) pt from the "
                        + "card's \(side) edge, under \(Self.points(least)) pt; card "
                        + Self.points(card))
            }
        }
        return found
    }

    /// A rect as x, y, width and height in points, to a tenth.
    static func points(_ rect: CGRect) -> String {
        "(x \(points(rect.minX)), y \(points(rect.minY)), w \(points(rect.width)), "
            + "h \(points(rect.height)))"
    }

    static func points(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }
}

extension Offscreen {
    /// The named elements `view` draws, laid out as `host` lays it out, or nil when it names no
    /// card.
    static func drawnLayout<V: View>(
        _ view: V, size: Size, appearance: Appearance
    )
        -> DrawnLayout?
    {
        let seen = SeenMarks()
        let probed = view.overlayPreferenceValue(LayoutProbe.self) { marks in
            Color.clear
                .onGeometryChange(for: [DrawnLayout.Element].self) { proxy in
                    marks.map { DrawnLayout.Element(name: $0.name, frame: proxy[$0.bounds]) }
                } action: { elements in
                    seen.elements = elements
                }
        }
        return host(probed, size: size, appearance: appearance) { _ in
            DrawnLayout(seen.elements)
        }
    }
}

/// The marks the last layout reported.
@MainActor
private final class SeenMarks {
    var elements: [DrawnLayout.Element] = []
}
