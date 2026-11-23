import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Takes scrolling")
    struct TakesScrolling {
        @Test func thePersonsScrollMovesTheDayRightAfterAHeaderJump() async throws {
            try await UIWorld.run { world in
                let model = world.appState.history
                let calendar = AppClock.calendar
                let today = calendar.startOfDay(for: UIWorld.now)
                let oldest = try #require(calendar.date(byAdding: .day, value: -3, to: today))
                Offscreen.host(
                    world.environment(HistoryView(model: model)),
                    size: .fixed(CGSize(width: 700, height: 320)), appearance: .light
                ) { host in
                    model.show(day: oldest, scroll: true)
                    Self.pump(0.2)
                    #expect(model.shownDay == oldest)
                    let journal = Self.scrollView(in: host)
                    journal?.scrollWheel(with: Self.wheel(by: 4000))
                    Self.pump(0.2)
                    #expect(model.shownDay == today, "the header follows the person back to today")
                }
            }
        }

        @Test func aJumpToATakeKeepsItsDayWhileNewerRowsShowAboveIt() async throws {
            try await UIWorld.run { world in
                let model = world.appState.history
                let calendar = AppClock.calendar
                let today = calendar.startOfDay(for: UIWorld.now)
                let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
                let newestOfYesterday = try #require(
                    model.rows.first { calendar.isDate($0.startedAt, inSameDayAs: yesterday) })
                Offscreen.host(
                    world.environment(HistoryView(model: model)),
                    size: .fixed(CGSize(width: 700, height: 320)), appearance: .light
                ) { _ in
                    model.select(newestOfYesterday.id, scroll: true)
                    Self.pump(0.3)
                    #expect(model.shownDay == yesterday)
                }
            }
        }

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let table = view as? NSTableView { return table.enclosingScrollView }
            return view.subviews.lazy.compactMap(scrollView(in:)).first
        }

        private static func wheel(by points: Int32) -> NSEvent {
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points,
                wheel2: 0, wheel3: 0)
            return event.flatMap(NSEvent.init(cgEvent:)) ?? NSEvent()
        }
    }
}
