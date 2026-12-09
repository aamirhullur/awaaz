import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D285
    @MainActor
    @Suite("Ask card layout")
    struct AskCardLayout {
        nonisolated enum Shown: String, CaseIterable, CustomTestStringConvertible, Sendable {
            case parley, meet, huddle, event, long, longEvent

            var testDescription: String { rawValue }
        }

        static let drawn: Set<String> = [
            "icon", "title", "promise", "always", "always.label", "never", "notNow", "keep",
        ]

        static let rules = LayoutRules(
            edge: EdgeInsets(
                top: Brand.Meeting.padding, leading: Brand.Meeting.padding,
                bottom: Brand.Meeting.cardPaddingBottom, trailing: Brand.Meeting.padding))

        // ADR 0013 D285
        static let slack: CGFloat = 1

        static let longEvent =
            "Quarterly planning review for the Riverbend Conference Bridge rollout across the "
            + "northern and coastal regions"

        static func card(_ shown: Shown) throws -> (ask: AskCard.Ask, always: Bool) {
            guard shown != .longEvent else {
                return (
                    AskCard.Ask(
                        bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley",
                        event: longEvent),
                    false
                )
            }
            let found = try #require(MeetingLive.asks.first { $0.name == shown.rawValue })
            return (found.ask, found.always)
        }

        static func shortens(_ shown: Shown) -> Set<String> {
            switch shown {
            case .long: ["title", "always.label"]
            case .longEvent: ["title"]
            case .parley, .meet, .huddle, .event: []
            }
        }

        @Test(arguments: Shown.allCases)
        func everyControlStaysInsideTheCardWholeAndApart(_ shown: Shown) throws {
            let (ask, always) = try Self.card(shown)
            for appearance in Offscreen.Appearance.allCases {
                let layout = try #require(
                    Offscreen.drawnLayout(
                        AskCard(ask: ask, always: always)
                            .meetingSurface(radius: Brand.Meeting.radius)
                            .padding(12),
                        size: .width(Brand.Meeting.askWidth + 24), appearance: appearance),
                    "\(shown) names no card")
                #expect(
                    Set(layout.elements.map(\.name)) == Self.drawn,
                    "\(shown), \(appearance.rawValue) draws other elements")
                let problems =
                    Self.rules.problems(in: layout)
                    + Self.cutShort(
                        ask, in: layout, appearance: appearance, allowing: Self.shortens(shown))
                #expect(
                    problems.isEmpty,
                    "\(shown), \(appearance.rawValue):\n\(problems.joined(separator: "\n"))")
            }
        }

        // ADR 0013 D285
        static func cutShort(
            _ ask: AskCard.Ask, in layout: DrawnLayout, appearance: Offscreen.Appearance,
            allowing shortens: Set<String>
        ) -> [String] {
            let labels: [(name: String, text: String, font: Font)] = [
                ("title", ask.title, Brand.Meeting.title),
                ("promise", AskCard.promise, Brand.Meeting.cardDetail),
                ("always.label", ask.alwaysTitle, Brand.Meeting.cardDetail),
                ("never", AskCard.neverTitle, Brand.Meeting.cardDetail),
            ]
            let kept = labels.filter { !shortens.contains($0.name) }
            let frames = Dictionary(
                layout.elements.map { ($0.name, $0.frame) }, uniquingKeysWith: { first, _ in first }
            )
            let measured = VStack(alignment: .leading, spacing: 0) {
                ForEach(kept.indices, id: \.self) { index in
                    Text(verbatim: kept[index].text)
                        .font(kept[index].font)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutProbe(kept[index].name)
                        .frame(
                            width: (frames[kept[index].name]?.width ?? 0) + slack,
                            alignment: .leading)
                }
            }
            .layoutProbe("card")
            .meetingSurface(radius: Brand.Meeting.radius)
            guard
                let whole = Offscreen.drawnLayout(
                    measured, size: .width(Brand.Meeting.askWidth + 24), appearance: appearance)
            else { return ["the labels' measure names no card"] }
            return kept.compactMap { label in
                guard let frame = frames[label.name] else { return "\(label.name) is not drawn" }
                guard let needed = whole.elements.first(where: { $0.name == label.name })?.frame
                else { return "\(label.name) was not measured" }
                guard needed.height > frame.height + slack else { return nil }
                return "\(label.name) \(LayoutRules.points(frame)) is cut short: its whole text "
                    + "needs \(LayoutRules.points(needed.height)) pt of height at "
                    + "\(LayoutRules.points(frame.width + slack)) pt wide"
            }
        }
    }
}
