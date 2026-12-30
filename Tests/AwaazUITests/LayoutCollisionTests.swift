import AwaazCore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D285
    @MainActor
    @Suite("Layout collisions")
    struct LayoutCollisions {
        struct PanelState: CustomTestStringConvertible {
            let name: String
            let shows: Set<String>
            let setUp: (PreviewModel) -> Void

            var testDescription: String { name }
        }

        static let text = LandingSnapshots.text

        // ADR 0011 D352
        static let rules = LayoutRules(overhanging: ["lockBadge"])

        private static let carry: Set<String> = ["done", "done.esc"]

        static let states: [PanelState] = [
            card("listening", shows: ["hint"]) { $0.deviceName = "MacBook Pro Microphone" },
            card("listening, locked", shows: ["hint", "lockBadge"]) {
                $0.isLocked = true
                $0.lockHint = "Press Right Option to stop"
            },
            card("writing") { $0.phase = .writing },
            card("inserted") { $0.phase = .inserted },
            card("pointed") { $0.phase = .landed(.pointed) },
            card("remembered") { $0.phase = .landed(.remembered(app: "Tern Pad")) },
            card("dropped") { $0.phase = .landed(.dropped(app: "Messages")) },
            card("carrying", shows: carry) { $0.phase = .carrying },
            card("carryMissed", shows: carry) { $0.phase = .carryMissed },
            card("carryingAside", shows: carry) {
                $0.phase = .carrying
                $0.standsAside = true
            },
            card("leftOnClipboard") { $0.phase = .leftOnClipboard },
            card("clipboardFallback") { $0.phase = .clipboardFallback },
            card("password field") { $0.phase = .error(PreviewPhase.passwordFieldCaption) },
            card("microphone gone") {
                $0.phase = .delivered(.refused, after: .init(endedByItself: true))
            },
            card("words missed") {
                $0.phase = .delivered(.refused, after: .init(missedWords: true))
            },
            card("microphone gone, words missed") {
                $0.phase = .delivered(
                    .rejected, after: .init(endedByItself: true, missedWords: true))
            },
            card("microphone gone, nothing heard") {
                $0.phase = .unheard(after: .init(endedByItself: true))
            },
            card("microphone silent, nothing heard") {
                $0.phase = .unheard(after: .init(missedWords: true))
            },
            pill("armed") { $0.phase = .armed },
            pill("listening") { $0.phase = .listening },
            pill("listening, locked", shows: ["lockBadge"]) {
                $0.isLocked = true
                $0.phase = .listening
            },
            pill("carrying", shows: carry) { $0.phase = .carrying },
            pill("nothingHeard") { $0.phase = .nothingHeard },
            pill("copied") { $0.phase = .copied },
            pill("undone") { $0.phase = .undone },
            pill("nothing to undo") { $0.phase = .error(PreviewPhase.nothingToUndoCaption) },
            pill("undo refused") { $0.phase = .error(PreviewPhase.undoRefusedCaption) },
            pill("not copied") { $0.phase = .error(PreviewPhase.notCopiedCaption) },
            notice(
                "added, first ever", shows: ["topLine", "keys", "keys.cap", "button", "lines"],
                .added(
                    [.init(old: "a etme", new: "Aetme")], ownsKeys: true, firstEver: true)),
            notice(
                "added, three", shows: ["topLine", "button"],
                .added(
                    [
                        .init(old: "a etme", new: "Aetme"),
                        .init(old: "post gres", new: "Postgres"),
                        .init(old: "g r d b", new: "GRDB"),
                    ], ownsKeys: false, firstEver: false)),
            notice("removed, put back", shows: ["button"], .removed(puttingBack: "a etme")),
            notice("removed", .removed),
            notice("rule back", .ruleBack(heard: "post gres", written: "Postgres")),
            notice("undone twice", .undoneTwice),
            notice(
                "misfire", shows: ["topLine", "button"],
                .misfire(written: "Aetme", rule: "a etme to Aetme")),
        ]

        @Test func noDrawnElementTouchesAnotherOrTheCardsEdge() async throws {
            try await UIWorld.run { _ in
                let models = Self.states.map { state in
                    let model = PreviewModel()
                    model.wordClock = { .distantPast }
                    model.autoHides = false
                    state.setUp(model)
                    // ADR 0013 D286
                    model.carryStartedAt = .distantFuture
                    model.isPresented = true
                    return (state, model)
                }
                for (state, model) in models {
                    let name = state.name
                    for appearance in Offscreen.Appearance.allCases {
                        let layout = try #require(
                            Offscreen.drawnLayout(
                                PreviewView(model: model).padding(24),
                                size: .width(Brand.Panel.cardWidth + 48), appearance: appearance),
                            "\(name) names no card")
                        #expect(
                            Set(layout.elements.map(\.name)) == state.shows,
                            "\(name), \(appearance.rawValue) draws other elements")
                        let problems = Self.rules.problems(in: layout)
                        #expect(
                            problems.isEmpty,
                            "\(name), \(appearance.rawValue):\n\(problems.joined(separator: "\n"))")
                    }
                }
            }
        }

        @Test(arguments: [(false, false), (true, false), (false, true)])
        func miniPillElementsKeepApart(paused: Bool, recording: Bool) async throws {
            try await UIWorld.run { world in
                world.appState.isPaused = paused
                if recording {
                    await world.appState.meetings.open(world.store)
                    await world.appState.record(UIWorld.callApp)
                    try #require(world.appState.meetings.recording != nil)
                }
                defer { if recording { world.appState.meetings.endAtQuit() } }
                let width =
                    Brand.Sidebar.width - Brand.Sidebar.padding.leading
                    - Brand.Sidebar.padding.trailing
                for appearance in Offscreen.Appearance.allCases {
                    let layout = try #require(
                        Offscreen.drawnLayout(
                            world.environment(MiniPill()), size: .width(width),
                            appearance: appearance))
                    #expect(Set(layout.elements.map(\.name)) == ["indicator", "title", "hint"])
                    let problems = LayoutRules(edge: Brand.MiniPill.padding).problems(in: layout)
                    #expect(
                        problems.isEmpty,
                        "mini pill, \(appearance.rawValue):\n\(problems.joined(separator: "\n"))")
                }
            }
        }

        // ADR 0013 D287
        @Test func rulesNameWhatTouchedWhat() throws {
            let card = DrawnLayout.Element(
                name: "card", frame: CGRect(x: 24, y: 24, width: 480, height: 98))
            let done = DrawnLayout.Element(
                name: "done", frame: CGRect(x: 418, y: 95, width: 72, height: 22))
            let esc = DrawnLayout.Element(
                name: "done.esc", frame: CGRect(x: 466, y: 98.5, width: 20, height: 15))
            let bar = DrawnLayout.Element(
                name: "meter", frame: CGRect(x: 38, y: 115, width: 452, height: 2))
            let badge = DrawnLayout.Element(
                name: "lockBadge", frame: CGRect(x: 482, y: 16, width: 16, height: 16))

            let fine = try #require(DrawnLayout([card, done, esc, badge]))
            #expect(Self.rules.problems(in: fine).isEmpty)

            let barUnderDone = try #require(DrawnLayout([card, done, esc, bar]))
            #expect(
                LayoutRules().problems(in: barUnderDone) == [
                    "done (x 418.0, y 95.0, w 72.0, h 22.0) and meter "
                        + "(x 38.0, y 115.0, w 452.0, h 2.0) overlap at "
                        + "(x 418.0, y 115.0, w 72.0, h 2.0)"
                ])

            let escOut = DrawnLayout.Element(
                name: "done.esc", frame: CGRect(x: 480, y: 98.5, width: 20, height: 15))
            let spilled = try #require(DrawnLayout([card, done, escOut]))
            #expect(
                LayoutRules().problems(in: spilled) == [
                    "done.esc (x 480.0, y 98.5, w 20.0, h 15.0) spills out of done "
                        + "(x 418.0, y 95.0, w 72.0, h 22.0)",
                    "done.esc (x 480.0, y 98.5, w 20.0, h 15.0) is 4.0 pt from the card's "
                        + "trailing edge, under 14.0 pt; card (x 24.0, y 24.0, w 480.0, h 98.0)",
                ])

            let badgeChecked = try #require(DrawnLayout([card, badge]))
            #expect(LayoutRules().problems(in: badgeChecked).count == 2)
            #expect(DrawnLayout([done]) == nil)
        }

        @Test func rulesHoldAtTheirStatedLimits() throws {
            let card = DrawnLayout.Element(
                name: "card", frame: CGRect(x: 24, y: 24, width: 480, height: 98))
            func element(
                _ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 50
            )
                -> DrawnLayout.Element
            {
                DrawnLayout.Element(name: name, frame: CGRect(x: x, y: y, width: width, height: 20))
            }
            func problems(_ elements: DrawnLayout.Element...) throws -> Int {
                try LayoutRules().problems(in: #require(DrawnLayout([card] + elements))).count
            }
            let left = element("left", 100, 60)

            #expect(try problems(left, element("right", 150, 60)) == 0, "sharing an edge")
            #expect(try problems(left, element("right", 149.5, 60)) == 0, "0.5 pt overlap")
            #expect(try problems(left, element("right", 149.25, 60)) == 1, "0.75 pt overlap")

            #expect(try problems(element("parent", 200, 60), element("parent.child", 200, 60)) == 0)
            #expect(
                try problems(element("parent", 200, 60), element("parent.child", 200, 60, 50.25))
                    == 1, "child 0.25 pt out of its parent")

            #expect(try problems(element("side", 440, 60)) == 0, "14 pt from the trailing edge")
            #expect(try problems(element("side", 440.25, 60)) == 1, "13.75 pt from it")
            #expect(try problems(element("low", 100, 98)) == 0, "4 pt from the bottom edge")
            #expect(try problems(element("low", 100, 98.25)) == 1, "3.75 pt from it")
        }

        private static func card(
            _ name: String, shows: Set<String> = [], _ setUp: @escaping (PreviewModel) -> Void
        ) -> PanelState {
            PanelState(name: "card \(name)", shows: shows.union(["text", "indicator", "caption"])) {
                model in
                model.phase = .listening
                model.setTranscript(committed: text, volatile: "")
                setUp(model)
            }
        }

        private static func pill(
            _ name: String, shows: Set<String> = [], _ setUp: @escaping (PreviewModel) -> Void
        ) -> PanelState {
            PanelState(name: "pill \(name)", shows: shows.union(["indicator", "caption"])) {
                model in
                model.phase = .armed
                setUp(model)
            }
        }

        private static func notice(
            _ name: String, shows: Set<String> = [], _ notice: PreviewNotice
        ) -> PanelState {
            PanelState(name: "notice \(name)", shows: shows.union(["indicator", "caption"])) {
                model in
                model.phase = .notice(notice)
            }
        }
    }
}
