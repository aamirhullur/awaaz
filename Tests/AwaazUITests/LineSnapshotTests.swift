import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D403
    @MainActor
    @Suite("Line snapshots")
    struct LineSnapshots {
        static let wide = CGSize(width: 1080, height: 740)

        private func demo(
            _ name: String, sizes: [(String, CGSize)] = [("wide", LineSnapshots.wide)],
            _ prepare: (UIWorld) async throws -> Void
        ) async throws {
            try await UIWorld.run(seeded: false, calendar: LineDemo.calendar) { world in
                try await AppClock.freeze(at: LineDemo.now) {
                    try await LineDemo.seed(world)
                    await world.appState.refreshCalendarAccess()
                    await world.appState.line.readEvents(from: world.appState.meetings)
                    await world.appState.line.reading?.value
                    for (size, points) in sizes {
                        for appearance in Offscreen.Appearance.allCases {
                            // ADR 0011 D416
                            try await prepare(world)
                            Snapshots.assertScreens(
                                LineFrame(world: world), size: .fixed(points),
                                named: "line-\(name)-\(size)", appearances: [appearance])
                        }
                    }
                }
            }
        }

        private static let both = [
            ("wide", wide), ("minimum", Snapshots.WindowSize.minimum.size),
        ]

        @Test func day() async throws {
            try await demo("day", sizes: Self.both) { _ in }
        }

        @Test func week() async throws {
            try await demo("week") { $0.appState.line.go(to: .week) }
        }

        @Test func call() async throws {
            try await demo("call", sizes: Self.both) { world in
                await LineDemo.open(LineDemo.releaseID, in: world)
            }
        }

        @Test func takeOpen() async throws {
            try await demo("take", sizes: Self.both) { world in
                let line = world.appState.line
                let row = try #require(line.shown.talks.first { $0.finalText.contains("matte") })
                line.show(.talk(row.id))
            }
        }

        // ADR 0011 D404
        @Test func lineOpen() async throws {
            try await demo("heard", sizes: Self.both) { world in
                await LineDemo.open(LineDemo.releaseID, in: world)
                let line = world.appState.line
                let call = try #require(line.focused)
                let turn = try #require(call.turns.last)
                line.show(.turn(call.id, turn.id))
            }
        }

        @Test func found() async throws {
            try await demo("found") { world in
                await LineDemo.ask("what did we say about the beta", in: world)
                #expect(world.appState.line.hits.count == 4)
            }
        }

        @Test func nothingFound() async throws {
            try await demo("nothingFound") { world in
                await LineDemo.ask("who mentioned the lighthouse", in: world)
                #expect(world.appState.line.search == .done)
            }
        }

        @Test func words() async throws {
            try await demo("words") { $0.appState.line.go(to: .words) }
        }

        // ADR 0011 D406
        @Test func theDayListsWhatYouSaidYouWould() async throws {
            try await UIWorld.run(seeded: false, calendar: LineDemo.calendar) { world in
                try await AppClock.freeze(at: LineDemo.now) {
                    try await LineDemo.seed(world)
                    let line = world.appState.line
                    let promises = line.promises(on: [line.shown])
                    #expect(
                        promises.map(\.text) == [
                            "I will write up the notes after this call.",
                            "I will send the draft over by Friday afternoon.",
                            "I will send you the cleaned file tomorrow morning.",
                        ])
                    let first = try #require(promises.first)
                    line.setDone(first, true)
                    #expect(
                        LineModel(defaults: world.appState.defaults).done == [first.id])
                    let open = try #require(line.leftOpen(with: ["Priya", "Tom"]))
                    #expect(open.said.text == "Who tells support about the new help page?")
                }
            }
        }

        // ADR 0011 D413
        @Test func deletingEverythingEmptiesTheLine() async throws {
            try await UIWorld.run(seeded: false, calendar: LineDemo.calendar) { world in
                try await AppClock.freeze(at: LineDemo.now) {
                    try await LineDemo.seed(world)
                    let line = world.appState.line
                    #expect(line.shown.calls.count == 3)
                    await LineDemo.ask("beta", in: world)
                    #expect(!line.hits.isEmpty)
                    world.appState.deleteEverything()
                    #expect(line.days.allSatisfy { $0.calls.isEmpty && $0.talks.isEmpty })
                    #expect(line.hits.isEmpty)
                }
            }
        }

        @Test func empty() async throws {
            try await UIWorld.run(seeded: false) { world in
                world.appState.showsLine = true
                Snapshots.assertScreens(
                    LineFrame(world: world), size: .fixed(Self.wide), named: "line-empty-wide")
            }
        }
    }
}

// ADR 0011 D404
@MainActor
private struct LineFrame: View {
    let world: UIWorld

    private static let bar: CGFloat = 52
    private static let lights: CGFloat = 84

    var body: some View {
        let line = world.appState.line
        VStack(spacing: 0) {
            HStack {
                LineCrumbs(line: line)
                Spacer()
                LineTools(line: line) {}
            }
            .padding(.leading, Self.lights)
            .padding(.trailing, Brand.Spacing.lg)
            .frame(height: Self.bar)
            world.environment(MainWindow())
        }
    }
}
