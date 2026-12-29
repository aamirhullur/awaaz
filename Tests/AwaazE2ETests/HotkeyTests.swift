import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0013 D178
    @Suite @MainActor struct Hotkey {
        static let heard = "hello there"

        static func withTakes(
            _ name: String = #function, tapsToToggle: Bool = false,
            _ body: (AppSession) async throws -> Void
        ) async throws {
            try await withApp(
                name, opensWindow: false,
                arguments: { _ in
                    [E2EMode.heardFlag, heard] + (tapsToToggle ? [] : [E2EMode.holdToTalkFlag])
                }, body)
        }

        static func landed(_ app: AppSession) -> String? {
            app.landings.first?.trimmingCharacters(in: .whitespaces)
        }

        static func storedOneTake(
            _ app: AppSession, afterCancelled cancelled: Int = 0
        ) async throws {
            let expected = app.fixture.takes.count + cancelled + 1
            try await Wait.until("one landed take stored", timeout: .seconds(10)) {
                app.storedTakes == expected
            }
            #expect(app.landings.count == 1)
        }

        // ADR 0001 D83
        static func storedCancelledTake(_ app: AppSession) async throws {
            let expected = app.fixture.takes.count + 1
            try await Wait.until("the cancelled take stored", timeout: .seconds(10)) {
                app.storedTakes == expected
            }
            #expect(app.landings.isEmpty)
        }

        // ADR 0001 D83
        static func waitForWords(_ app: AppSession) async throws {
            try await Wait.until("the words on the pill", timeout: .seconds(10)) {
                app.pillWindow?.first(.containing(heard)) != nil
            }
        }

        static func lockedTake(
            _ app: AppSession, lockingWith gesture: KeyStep = .doubleTap
        )
            async throws
        {
            app.keys(gesture)
            try await app.waitForLock()
            app.keys(.tap)
            try await Wait.until("one take landed", timeout: .seconds(10)) {
                app.landings.count == 1
            }
        }

        @Test func aDoubleTapLocksAndATapStopsAndLands() async throws {
            try await Self.withTakes { app in
                app.keys(.doubleTap)
                try await app.waitForLock()
                let window = try #require(app.pillWindow)
                try await app.screenshot(
                    "hotkey-locked", window: window, comparesWithReference: false)
                app.keys(.tap)
                try await Wait.until("the take to land", timeout: .seconds(10)) {
                    app.landings.count == 1
                }
                #expect(app.pill?.showsLockBadge != true)
                let text = try #require(Self.landed(app))
                #expect(text.localizedCaseInsensitiveContains(Self.heard))
                try await Self.storedOneTake(app)
            }
        }

        // ADR 0004 D46
        @Test func escapeOnALockedTakeKeepsItUnpasted() async throws {
            try await Self.withTakes { app in
                app.keys(.doubleTap)
                try await app.waitForLock()
                try await Self.waitForWords(app)
                app.keys(.escape)
                try await Wait.until("the lock badge to go") { app.pill?.showsLockBadge != true }
                try await app.waitForPillGone()
                try await Self.storedCancelledTake(app)
                try await Self.lockedTake(app)
                try await Self.storedOneTake(app, afterCancelled: 1)
            }
        }

        // ADR 0008 D142
        @Test func aDictatedTakeLandsWithoutFillersOrStutters() async throws {
            let heard =
                "um I I think the the plan is er very very good uh call room one one and ask Velda Velda at the ER"
            try await withApp(
                opensWindow: false,
                arguments: { _ in [E2EMode.heardFlag, heard, E2EMode.holdToTalkFlag] }
            ) { app in
                try await Self.lockedTake(app)
                let text = try #require(Self.landed(app))
                try? "heard: \(heard)\nlanded: \(text)\n".write(
                    to: app.artifacts.appending(path: "cleanup.txt"), atomically: true,
                    encoding: .utf8)
                #expect(
                    text
                        == "I think the plan is very very good call room one one and ask Velda Velda at the ER"
                )
            }
        }

        // ADR 0004 D47
        @Test func aLockMadeInABurstStillStopsOnTheNextTap() async throws {
            try await Self.withTakes { app in
                app.keys(.tap, .press, .otherKey, .release, .doubleTap)
                try await app.waitForLock()
                app.keys(.tap)
                try await Wait.until("the take to land", timeout: .seconds(10)) {
                    app.landings.count == 1
                }
                try await Wait.until("the lock badge to go") { app.pill?.showsLockBadge != true }
                try await Self.storedOneTake(app)
            }
        }

        @Test func aTapLocksAndTheNextTapStopsAndLands() async throws {
            try await Self.withTakes(tapsToToggle: true) { app in
                app.keys(.tap)
                try await app.waitForLock()
                let window = try #require(app.pillWindow)
                try await app.screenshot(
                    "hotkey-toggle-locked", window: window, comparesWithReference: false)
                app.keys(.tap)
                try await Wait.until("the take to land", timeout: .seconds(10)) {
                    app.landings.count == 1
                }
                #expect(app.pill?.showsLockBadge != true)
                let text = try #require(Self.landed(app))
                #expect(text.localizedCaseInsensitiveContains(Self.heard))
                try await Self.storedOneTake(app)
            }
        }

        // ADR 0004 D49
        @Test func escapeOnATappedTakeKeepsItUnpasted() async throws {
            try await Self.withTakes(tapsToToggle: true) { app in
                app.keys(.tap)
                try await app.waitForLock()
                try await Self.waitForWords(app)
                app.keys(.escape)
                try await Wait.until("the lock badge to go") { app.pill?.showsLockBadge != true }
                try await app.waitForPillGone()
                try await Self.storedCancelledTake(app)
                try await Self.lockedTake(app, lockingWith: .tap)
                try await Self.storedOneTake(app, afterCancelled: 1)
            }
        }

        // ADR 0004 D50
        @Test func aToggledEscapeAndTapInOneBurstStartANewTake() async throws {
            try await Self.withTakes(tapsToToggle: true) { app in
                app.keys(.tap)
                try await app.waitForLock()
                try await Self.waitForWords(app)
                app.keys(.escape, .tap)
                try await app.waitForLock()
                app.keys(.tap)
                try await Wait.until("the new take to land", timeout: .seconds(10)) {
                    app.landings.count == 1
                }
                try await app.waitForPillGone()
                try await Self.storedOneTake(app, afterCancelled: 1)
            }
        }

        // ADR 0004 D51
        @Test func anotherKeyOnATappingPressStoresNothing() async throws {
            try await Self.withTakes(tapsToToggle: true) { app in
                app.keys(.press, .otherKey, .release)
                try await app.waitForPillGone()
                #expect(app.landings.isEmpty)
                try await Self.lockedTake(app, lockingWith: .tap)
                try await app.waitForPillGone()
                try await Self.storedOneTake(app)
            }
        }
    }
}
