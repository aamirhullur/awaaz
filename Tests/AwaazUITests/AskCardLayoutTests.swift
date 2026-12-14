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
            case parley, meet, huddle, event, long, longEvent, plain

            var testDescription: String { rawValue }
        }

        nonisolated enum Notice: String, CaseIterable, CustomTestStringConvertible, Sendable {
            case huddle, event, long, longEvent

            var testDescription: String { rawValue }
        }

        static let rules = LayoutRules(
            edge: EdgeInsets(
                top: Brand.Meeting.padding, leading: Brand.Meeting.padding,
                bottom: Brand.Meeting.cardPaddingBottom, trailing: Brand.Meeting.padding))

        // ADR 0013 D285
        static let slack: CGFloat = 1

        static func ask(_ shown: Shown) throws -> (ask: AskCard.Ask, icon: NSImage?) {
            let found = try #require(MeetingLive.asks.first { $0.name == shown.rawValue })
            return (found.ask, found.hasIcon ? MeetingLive.standInIcon : nil)
        }

        static func notice(_ shown: Notice) throws -> (title: String, icon: NSImage?) {
            let found = try #require(MeetingLive.notices.first { $0.name == shown.rawValue })
            return (found.title, found.hasIcon ? MeetingLive.standInIcon : nil)
        }

        // ADR 0017 D56
        static func shortens(_ shown: Shown) -> Set<String> {
            switch shown {
            case .long, .longEvent: ["title", "detail"]
            case .parley, .meet, .huddle, .event, .plain: []
            }
        }

        static func layout(_ view: some View, appearance: Offscreen.Appearance) -> DrawnLayout? {
            Offscreen.drawnLayout(
                view.meetingSurface(radius: Brand.Meeting.radius).padding(12),
                size: .width(Brand.Meeting.askWidth + 24), appearance: appearance)
        }

        @Test(arguments: Shown.allCases)
        func everyControlStaysInsideTheCardWholeAndApart(_ shown: Shown) throws {
            let (ask, icon) = try Self.ask(shown)
            for appearance in Offscreen.Appearance.allCases {
                let layout = try #require(
                    Self.layout(AskCard(ask: ask, icon: icon), appearance: appearance),
                    "\(shown) names no card")
                #expect(
                    Set(layout.elements.map(\.name))
                        == ["icon", "title", "detail", "keep", "notNow"],
                    "\(shown), \(appearance.rawValue) draws other elements")
                let problems =
                    Self.rules.problems(in: layout)
                    + Self.cutShort(
                        [("title", ask.title), ("detail", ask.detail)], in: layout,
                        appearance: appearance, allowing: Self.shortens(shown))
                #expect(
                    problems.isEmpty,
                    "\(shown), \(appearance.rawValue):\n\(problems.joined(separator: "\n"))")
            }
        }

        // ADR 0017 D56
        @Test(arguments: Notice.allCases)
        func theNoticeKeepsStopInsideTheCardWholeAndApart(_ shown: Notice) throws {
            let (title, icon) = try Self.notice(shown)
            for appearance in Offscreen.Appearance.allCases {
                let layout = try #require(
                    Self.layout(KeepingNotice(title: title, icon: icon), appearance: appearance),
                    "\(shown) names no notice")
                #expect(
                    Set(layout.elements.map(\.name)) == ["icon", "title", "detail", "stop"],
                    "\(shown), \(appearance.rawValue) draws other elements")
                let shortens: Set<String> = shown == .long || shown == .longEvent ? ["title"] : []
                let problems =
                    Self.rules.problems(in: layout)
                    + Self.cutShort(
                        [("title", title), ("detail", AskCard.promise)], in: layout,
                        appearance: appearance, allowing: shortens)
                #expect(
                    problems.isEmpty,
                    "\(shown), \(appearance.rawValue):\n\(problems.joined(separator: "\n"))")
            }
        }

        // ADR 0017 D56
        static let worst: [(name: String, ask: AskCard.Ask)] = [
            ("one letter", AskCard.Ask(bundleID: "com.example.q", call: "Q call", ruleName: "Q")),
            (
                "accented",
                AskCard.Ask(
                    bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley",
                    event: "Revue de conception avec \u{C9}lo\u{EF}se \u{D0}\u{1EB7}ng")
            ),
            (
                "emoji",
                AskCard.Ask(
                    bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley",
                    event: "\u{1F680} Launch sync \u{1F389}")
            ),
            (
                "unbroken",
                AskCard.Ask(
                    bundleID: "com.example.ember", call: "Google Meet call",
                    ruleName: "Google Meet",
                    event: "https://meet.google.com/abc-defg-hij?authuser=2")
            ),
            (
                "long plain",
                AskCard.Ask(
                    bundleID: "com.example.ember",
                    call: "Riverbend Conference Bridge Enterprise Edition call",
                    ruleName: "Riverbend Conference Bridge Enterprise Edition", takesAlways: false)
            ),
        ]

        // ADR 0017 D56
        @Test func theWorstNamesKeepKeepAndTheCloseButtonWholeAndInside() throws {
            for (name, ask) in Self.worst {
                for appearance in Offscreen.Appearance.allCases {
                    for drawn in [
                        AnyView(AskCard(ask: ask, icon: nil)),
                        AnyView(
                            KeepingNotice(
                                title: KeepingNotice.title(call: ask.call, event: ask.event),
                                icon: nil)),
                    ] {
                        let layout = try #require(
                            Self.layout(drawn, appearance: appearance), "\(name) names no card")
                        let problems = Self.rules.problems(in: layout)
                        #expect(
                            problems.isEmpty,
                            "\(name), \(appearance.rawValue):\n\(problems.joined(separator: "\n"))")
                        let title = try #require(layout.elements.first { $0.name == "title" })
                        #expect(
                            title.frame.height < 40, "\(name): the title takes at most two lines")
                    }
                }
            }
        }

        // ADR 0013 D285
        @Test func aLabelDrawnTooNarrowForItsTextIsCutShort() throws {
            let (ask, _) = try Self.ask(.parley)
            let narrow = CGRect(x: 300, y: 60, width: 24, height: 15)
            let layout = try #require(
                DrawnLayout([
                    .init(
                        name: "card",
                        frame: CGRect(x: 0, y: 0, width: Brand.Meeting.askWidth, height: 60)),
                    .init(name: "detail", frame: narrow),
                ]))
            for appearance in Offscreen.Appearance.allCases {
                let problems = Self.cutShort(
                    [("title", ask.title), ("detail", ask.detail)], in: layout,
                    appearance: appearance, allowing: ["title"])
                #expect(
                    problems.count == 1
                        && problems.first?.hasPrefix(
                            "detail \(LayoutRules.points(narrow)) is cut short") == true,
                    "\(appearance.rawValue): \(problems)")
            }
        }

        // ADR 0013 D285
        static func cutShort(
            _ labels: [(name: String, text: String)], in layout: DrawnLayout,
            appearance: Offscreen.Appearance, allowing shortens: Set<String>
        ) -> [String] {
            let fonts = ["title": Brand.Meeting.title, "detail": Brand.Meeting.cardDetail]
            let kept = labels.filter { !shortens.contains($0.name) }
            let frames = Dictionary(
                layout.elements.map { ($0.name, $0.frame) }, uniquingKeysWith: { first, _ in first }
            )
            let measured = VStack(alignment: .leading, spacing: 0) {
                ForEach(kept.indices, id: \.self) { index in
                    Text(verbatim: kept[index].text)
                        .font(fonts[kept[index].name] ?? Brand.Meeting.cardDetail)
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
                guard needed.height > 0 else { return "\(label.name) measured no height" }
                guard needed.height > frame.height + slack else { return nil }
                return "\(label.name) \(LayoutRules.points(frame)) is cut short: its whole text "
                    + "needs \(LayoutRules.points(needed.height)) pt of height at "
                    + "\(LayoutRules.points(frame.width + slack)) pt wide"
            }
        }
    }
}
