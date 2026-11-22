import AppKit
import SwiftUI

@testable import Awaaz

// ADR 0013 D257
nonisolated struct DrawnLayout: Equatable {
    struct Element: Equatable {
        let name: String
        let frame: CGRect

        var parent: String? {
            name.lastIndex(of: ".").map { String(name[..<$0]) }
        }

        func isInside(_ other: Element) -> Bool {
            name.hasPrefix(other.name + ".")
        }
    }

    let card: CGRect
    let elements: [Element]

    init?(_ marks: [Element]) {
        guard let card = marks.first(where: { $0.name == "card" }) else { return nil }
        self.card = card.frame
        elements = marks.filter { $0.name != "card" }
    }
}

nonisolated struct LayoutRules {
    struct Pair: Hashable {
        let names: Set<String>

        init(_ first: String, _ second: String) {
            names = [first, second]
        }
    }

    // ADR 0013 D258
    static let overlapAllowance: CGFloat = 0.5

    // ADR 0013 D259
    static let noise: CGFloat = 0.01

    // ADR 0013 D260
    var edge = EdgeInsets(
        top: 4, leading: Brand.Panel.paddingHorizontal, bottom: 4,
        trailing: Brand.Panel.paddingHorizontal)

    var overhanging: Set<String> = []

    var stacked: Set<Pair> = []

    func problems(in layout: DrawnLayout) -> [String] {
        let elements = layout.elements
        var found: [String] = []
        for child in elements {
            guard let parent = child.parent else { continue }
            guard let outer = elements.first(where: { $0.name == parent }) else {
                found.append("\(child.name) has no \(parent) to sit in")
                continue
            }
            let inside = child.frame.insetBy(dx: Self.noise, dy: Self.noise)
            if !outer.frame.contains(inside) {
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
                let overlap = first.frame.intersection(second.frame)
                guard !overlap.isNull, overlap.width > Self.overlapAllowance,
                    overlap.height > Self.overlapAllowance
                else { continue }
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
            for (side, gap, least) in gaps where gap < least - Self.noise {
                found.append(
                    "\(element.name) \(Self.points(frame)) is \(Self.points(gap)) pt from the "
                        + "card's \(side) edge, under \(Self.points(least)) pt; card "
                        + Self.points(card))
            }
        }
        return found
    }

    static func points(_ rect: CGRect) -> String {
        "(x \(points(rect.minX)), y \(points(rect.minY)), w \(points(rect.width)), "
            + "h \(points(rect.height)))"
    }

    static func points(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }
}

extension Offscreen {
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

@MainActor
private final class SeenMarks {
    var elements: [DrawnLayout.Element] = []
}
