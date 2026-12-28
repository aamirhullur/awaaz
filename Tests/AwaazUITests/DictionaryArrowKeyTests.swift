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
        private static func seed(_ world: UIWorld, count: Int = 60) throws {
            for index in 0..<count {
                try world.store.setReplacement(
                    Replacement(spoken: "word \(index)", written: "Word \(index)"),
                    at: UIWorld.now.addingTimeInterval(-Double(index) * 60))
            }
            world.appState.vocabulary.reload()
        }

        @Test func anArrowKeyAsksForTheRowItReaches() async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(world)
                let model = world.appState.vocabulary
                let rows = try world.environment(DictionaryPage()).inspect()
                    .find(ViewType.LazyVStack.self)
                try rows.callOnMoveCommand(.down)
                #expect(model.scrollRequest == model.shownReplacements.first.map { $0.id })
                model.scrollRequest = nil
                try rows.callOnMoveCommand(.up)
                #expect(model.scrollRequest == model.shownReplacements.last.map { $0.id })
            }
        }

        @Test func aRowAskedForComesIntoViewAndNoFurther() async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(world)
                let model = world.appState.vocabulary
                let rows = model.shownReplacements.map(\.id)
                try #require(rows.count == 60)
                try Offscreen.host(
                    world.environment(DictionaryPage()),
                    size: .fixed(CGSize(width: 900, height: 500)), appearance: .light
                ) { host in
                    let clip = try #require(Self.scrollView(in: host)).contentView
                    @MainActor func offset(after row: String) -> CGFloat {
                        model.scrollRequest = row
                        Self.pump(0.2)
                        return clip.bounds.origin.y
                    }
                    #expect(clip.bounds.origin.y == 0)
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

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(scrollView(in:)).first
        }
    }
}
