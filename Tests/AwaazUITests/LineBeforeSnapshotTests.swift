import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D403
    @MainActor
    @Suite("Line before")
    struct LineBeforeSnapshots {
        private func before(_ name: String, _ prepare: (UIWorld) async throws -> Void) async throws
        {
            try await UIWorld.run(seeded: false, calendar: LineDemo.calendar) { world in
                try await AppClock.freeze(at: LineDemo.now) {
                    try await LineDemo.seed(world)
                    world.appState.showsLine = false
                    await world.appState.refreshCalendarAccess()
                    try await prepare(world)
                    Snapshots.assertScreens(
                        world.environment(MainWindow()), size: .fixed(LineSnapshots.wide),
                        named: "before-\(name)")
                }
            }
        }

        @Test func today() async throws {
            try await before("today") { $0.appState.page = .today }
        }

        @Test func takes() async throws {
            try await before("takes") { $0.appState.page = .takes }
        }

        @Test func call() async throws {
            try await before("call") { $0.appState.openMeeting(LineDemo.releaseID) }
        }
    }
}
