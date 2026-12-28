import AppKit
import AwaazCore
import AwaazStore
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D204
    @MainActor
    @Suite("Dictionary arrow keys")
    struct DictionaryArrowKeys {
        private static let count = 60
        nonisolated static let tabs: [DictionaryRows.Tab] = [.all, .snippets, .neverLearn]

        @Test(arguments: tabs)
        func anArrowKeyScrollsToTheRowItReaches(tab: DictionaryRows.Tab) async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(world, tab: tab)
                try Self.host(world) { clip in
                    #expect(clip.bounds.origin.y == 0)
                    try Self.press(.up, in: world)
                    let last = clip.bounds.origin.y
                    #expect(last > 500, "up from no row reaches the last one, at the bottom")
                    try Self.press(.down, in: world)
                    #expect(clip.bounds.origin.y < last - 500, "down reaches the first one")
                }
            }
        }

        @Test(arguments: tabs)
        func aRowAskedForComesIntoViewAndNoFurther(tab: DictionaryRows.Tab) async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(world, tab: tab)
                let model = world.appState.vocabulary
                let rows = Self.rowIDs(model)
                try #require(rows.count == Self.count)
                try Self.host(world) { clip in
                    @MainActor func offset(after row: String) -> CGFloat {
                        model.scrollRequest = row
                        Self.pump(0.2)
                        return clip.bounds.origin.y
                    }
                    #expect(offset(after: rows[0]) == 0, "a row in view moves nothing")
                    let far = offset(after: rows[40])
                    #expect(far > 500, "a row below the window scrolls to it")
                    let next = offset(after: rows[41])
                    #expect(next > far && next - far < 100, "one row down scrolls one row")
                    #expect(offset(after: rows[40]) == next, "one row back up is still in view")
                    #expect(offset(after: rows[0]) < far, "the first row scrolls back up")
                    #expect(model.scrollRequest == nil)
                }
            }
        }

        private static func seed(_ world: UIWorld, tab: DictionaryRows.Tab) throws {
            for index in 0..<count {
                let at = UIWorld.now.addingTimeInterval(-Double(index) * 60)
                switch tab {
                case .neverLearn:
                    try world.store.addNeverLearn(
                        NeverLearnPair(heard: "word \(index)", written: "ward \(index)", at: at))
                case .snippets:
                    try world.store.setSnippet(
                        Snippet(trigger: "word \(index)", text: "Word \(index)"))
                default:
                    try world.store.setReplacement(
                        Replacement(spoken: "word \(index)", written: "Word \(index)"), at: at)
                }
            }
            world.appState.vocabulary.tab = tab
            world.appState.vocabulary.reload()
        }

        private static func rowIDs(_ model: VocabularyModel) -> [String] {
            switch model.tab {
            case .neverLearn: model.shownNeverLearn.map { NeverLearnTable.Line(pair: $0).id }
            case .snippets: model.shownSnippets.map(\.id)
            default: model.shownReplacements.map(\.id)
            }
        }

        private static func host(_ world: UIWorld, _ body: (NSClipView) throws -> Void) throws {
            try Offscreen.host(
                world.environment(DictionaryPage()),
                size: .fixed(CGSize(width: 900, height: 500)), appearance: .light
            ) { host in
                let scroll = try #require(scrollView(in: host))
                try body(scroll.contentView)
            }
        }

        private static func press(_ key: MoveCommandDirection, in world: UIWorld) throws {
            try world.environment(DictionaryPage()).inspect()
                .find(ViewType.LazyVStack.self).callOnMoveCommand(key)
            pump(0.2)
        }

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(scrollView(in:)).first
        }
    }
}
