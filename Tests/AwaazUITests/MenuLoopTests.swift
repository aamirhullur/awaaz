import AppKit
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Menu loop")
    struct MenuLoop {
        @MainActor final class Seen {
            var queueAnswered = false
            var jobRan = false
            var answeredWhileOpen = false
            var ranWhileOpen = false
            var closed = false
        }

        // ADR 0012 D69
        @Test func thePanelsMenuActionLeavesTheMainQueueAnsweringWhileItsLoopRuns() async throws {
            try await UIWorld.run(seeded: false) { world in
                let item = AwaazStatusItem(appState: world.appState)
                let seen = Seen()
                item.pressMenu = { _ in
                    DispatchQueue.main.async { seen.queueAnswered = true }
                    Task { @MainActor in seen.jobRan = true }
                    let giveUp = Date(timeIntervalSinceNow: 2)
                    while !(seen.queueAnswered && seen.jobRan), Date() < giveUp {
                        RunLoop.current.run(
                            mode: .default, before: Date(timeIntervalSinceNow: 0.05))
                    }
                    seen.answeredWhileOpen = seen.queueAnswered
                    seen.ranWhileOpen = seen.jobRan
                    seen.closed = true
                }
                item.panelActions.menu()
                #expect(await eventually { seen.closed })
                #expect(seen.answeredWhileOpen, "the main queue waited for the menu's loop to end")
                #expect(seen.ranWhileOpen, "a main actor job waited for the menu's loop to end")
            }
        }
    }
}
