import AppKit
import AwaazCore
import AwaazStore
import Darwin
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// How long the Takes page takes with a full list, offscreen: opening it, scrolling it top to
    /// bottom, opening takes, and the list's own derivations. Prints its numbers; run it with
    /// `AWAAZ_BENCH=1 swift test --filter TakesBenchmark` before and after a change. It asserts
    /// nothing about time, which depends on the Mac.
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct TakesBenchmark {
        static let size = CGSize(width: 1340, height: 780)

        @Test func aFullListOfTakes() async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(HistoryModel.limit, into: world.store)
                world.appState.history.reload()
                world.appState.page = .takes
                let model = world.appState.history
                #expect(model.rows.count == HistoryModel.limit)

                let derive = Self.cost {
                    for _ in 0..<100 { _ = model.sections }
                }
                print("BENCH sections x100: \(Self.millions(derive))")

                let opened = Self.instructions()
                Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    print("BENCH open: \(Self.millions(Self.instructions() - opened))")
                    guard let table = Self.table(in: host) else {
                        Issue.record("no table in the Takes page")
                        return
                    }
                    let rows = table.numberOfRows
                    let scroll = Self.cost {
                        for row in stride(from: 0, to: rows, by: 2) {
                            table.scrollRowToVisible(row)
                            Self.turn(host)
                        }
                        for row in stride(from: rows - 1, through: 0, by: -2) {
                            table.scrollRowToVisible(row)
                            Self.turn(host)
                        }
                    }
                    print("BENCH scroll \(rows) rows down and up: \(Self.millions(scroll))")

                    let ids = model.rows.prefix(20).map(\.id)
                    let select = Self.cost {
                        for id in ids {
                            model.select(id, scroll: true)
                            Self.turn(host)
                        }
                    }
                    print("BENCH open 20 takes: \(Self.millions(select))")

                    let search = Self.cost {
                        for query in ["m", "me", "mee", "meet", "meeti", "meetin", "meeting", ""] {
                            model.query = query
                            Self.turn(host)
                        }
                    }
                    print("BENCH type a search: \(Self.millions(search))")
                }
            }
        }

        /// Opening Today on a short day and on a long one: the list builds the rows in view
        /// only, so the long day should cost little more than its trace's extra bursts.
        @Test(arguments: [6, 300]) func todayOpens(takes: Int) async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(takes, into: world.store, spacing: 120)
                world.appState.history.reload()
                world.appState.page = .today
                let opened = Self.instructions()
                Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    Self.turn(host)
                    print(
                        "BENCH today, \(takes) takes: \(Self.millions(Self.instructions() - opened))"
                    )
                }
            }
        }

        /// One layout pass and one turn of the run loop, so SwiftUI's updates run.
        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
        }

        private static func table(in view: NSView) -> NSTableView? {
            // The sidebar's lists are tables too; the journal's is the one with the most rows.
            var tables: [NSTableView] = []
            func walk(_ view: NSView) {
                if let table = view as? NSTableView { tables.append(table) }
                view.subviews.forEach(walk)
            }
            walk(view)
            return tables.max { $0.numberOfRows < $1.numberOfRows }
        }

        /// The instructions `body` cost this process, in millions: unlike time, even CPU time,
        /// a busy Mac or a move to an efficiency core does not change it.
        private static func cost(_ body: () -> Void) -> UInt64 {
            let start = instructions()
            body()
            return instructions() - start
        }

        private static func instructions() -> UInt64 {
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            return result == 0 ? info.ri_instructions : 0
        }

        private static func millions(_ instructions: UInt64) -> String {
            String(format: "%.0f M instructions", Double(instructions) / 1e6)
        }

        /// `count` takes `spacing` seconds apart, over five days as it is, in four apps, some
        /// long, one in nine not landed.
        private static func seed(
            _ count: Int, into store: TakeStore, spacing: Double = 2160
        ) throws {
            let apps = [
                E2EFixture.notes, E2EFixture.mail, E2EFixture.textEdit, E2EFixture.messages,
            ]
            let texts = [
                "Yes.",
                "Could we move the meeting to Thursday morning instead?",
                "Look at the list again. I think the rows are redrawn on every scroll and that is "
                    + "why it feels slow, so measure it first and then change one thing at a time "
                    + "until the numbers move.",
                "Thanks for the notes, I will send the draft over by Friday afternoon.",
            ]
            for index in 0..<count {
                let start = UIWorld.now.addingTimeInterval(-Double(index) * spacing)
                let app = apps[index % apps.count]
                let text = texts[index % texts.count]
                let seconds = 2 + index % 40
                let take = TakeRecord(
                    startedAt: start, durationMs: seconds * 1000, rawText: text.lowercased(),
                    finalText: text, mode: .dictate, appBundleID: app.bundleID, appName: app.name,
                    windowTitle: nil,
                    receipt: index % 9 == 4
                        ? nil
                        : Receipt(
                            appName: app.name, bundleID: app.bundleID, text: text,
                            insertedAt: start.addingTimeInterval(Double(seconds))),
                    levels: E2EFixture.levels(seconds: seconds, seed: index),
                    microphone: "MacBook Pro Microphone", microphoneTransport: "builtIn")
                try store.save(take, audioData: nil)
            }
        }
    }
}
