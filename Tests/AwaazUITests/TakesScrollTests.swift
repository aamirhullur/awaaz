import AppKit
import AwaazCore
import AwaazStore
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

        @Test func theKeyboardMovesTheDayRightAfterAHeaderJump() async throws {
            try await UIWorld.run { world in
                let model = world.appState.history
                let calendar = AppClock.calendar
                let today = calendar.startOfDay(for: UIWorld.now)
                let oldest = try #require(calendar.date(byAdding: .day, value: -3, to: today))
                Offscreen.host(
                    world.environment(HistoryView(model: model)),
                    size: .fixed(CGSize(width: 700, height: 320)), appearance: .light
                ) { host in
                    let table = Self.table(in: host)
                    host.window?.makeFirstResponder(table)
                    model.show(day: oldest, scroll: true)
                    Self.pump(0.2)
                    #expect(model.shownDay == oldest)
                    Self.press(.home, in: host)
                    Self.pump(0.2)
                    #expect(model.shownDay == today, "Home takes the header back to today")
                    model.show(day: today, scroll: true)
                    Self.pump(0.2)
                    Self.press(.end, in: host)
                    Self.pump(0.2)
                    #expect(model.shownDay != today, "End takes the header to an older day")
                }
            }
        }

        @Test func aResizeKeepsTheHeadersDay() async throws {
            try await UIWorld.run { world in
                let model = world.appState.history
                let calendar = AppClock.calendar
                let today = calendar.startOfDay(for: UIWorld.now)
                let oldest = try #require(calendar.date(byAdding: .day, value: -3, to: today))
                Offscreen.host(
                    world.environment(HistoryView(model: model)),
                    size: .fixed(CGSize(width: 700, height: 520)), appearance: .light
                ) { host in
                    model.show(day: oldest, scroll: true)
                    Self.pump(0.2)
                    #expect(model.shownDay == oldest)
                    host.window?.setContentSize(CGSize(width: 700, height: 680))
                    Self.pump(0.2)
                    #expect(model.shownDay == oldest, "a taller window keeps the header's day")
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

        // ADR 0011 D157
        @Test func aJumpLandsNearATakeFarDownTheList() async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(500, into: world.store)
                let model = world.appState.history
                model.reload()
                model.show(day: UIWorld.now.addingTimeInterval(-499 * 7200), scroll: true)
                #expect(model.rows.count > 400)
                Offscreen.host(
                    world.environment(HistoryView(model: model)),
                    size: .fixed(CGSize(width: 700, height: 320)), appearance: .light
                ) { host in
                    for index in [400, 3, 250] {
                        let row = model.rows[index]
                        model.select(row.id, scroll: true)
                        Self.pump(0.3)
                        #expect(model.selected?.id == row.id)
                        guard let table = Self.table(in: host) else {
                            Issue.record("no table in the Takes page")
                            return
                        }
                        let shown = table.rows(in: table.visibleRect)
                        #expect(
                            abs(table.selectedRow - shown.location) < 20,
                            "take \(index) is row \(table.selectedRow), on screen are \(shown)")
                    }
                }
            }
        }

        // ADR 0011 D157
        @Test func selectingAllSelectsEveryTakeAndNoQuietLine() async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(30, into: world.store)
                let model = world.appState.history
                model.reload()
                let quiet = model.sections.flatMap(model.entries(of:)).filter { $0.row == nil }
                #expect(!quiet.isEmpty)
                Offscreen.host(
                    world.environment(HistoryView(model: model)),
                    size: .fixed(CGSize(width: 700, height: 320)), appearance: .light
                ) { host in
                    let table = Self.table(in: host)
                    host.window?.makeFirstResponder(table)
                    table?.selectAll(nil)
                    Self.pump(0.3)
                    #expect(model.selection == Set(model.rows.map(\.id)))
                }
            }
        }

        private static func seed(_ count: Int, into store: TakeStore) throws {
            for index in 0..<count {
                try store.save(
                    TakeRecord(
                        startedAt: UIWorld.now.addingTimeInterval(-Double(index) * 7200),
                        durationMs: 3000, rawText: "take \(index)", finalText: "Take \(index).",
                        mode: .dictate, appName: "Editor"),
                    audioData: nil)
            }
        }

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            table(in: view)?.enclosingScrollView
        }

        private static func table(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            return view.subviews.lazy.compactMap(table(in:)).first
        }

        private enum Key {
            case home, end
        }

        private static func press(_ key: Key, in view: NSView) {
            let (function, code): (Int, UInt16) =
                switch key {
                case .home: (NSHomeFunctionKey, 115)
                case .end: (NSEndFunctionKey, 119)
                }
            let characters = UnicodeScalar(function).map { String(Character($0)) } ?? ""
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.function],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: view.window?.windowNumber ?? 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code)
            if let event {
                // ADR 0013 D324
                NSApp.sendEvent(event)
                view.window?.sendEvent(event)
            }
        }

        private static func wheel(by points: Int32) -> NSEvent {
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points,
                wheel2: 0, wheel3: 0)
            return event.flatMap(NSEvent.init(cgEvent:)) ?? NSEvent()
        }
    }
}
