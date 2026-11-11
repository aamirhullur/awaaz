import Foundation
import Testing

@testable import Awaaz

extension E2E {
    /// The core take in the running app: keys posted to its hotkey, a tone for its microphone,
    /// fixed words for its recognizer, and a pretend field it pastes into, whose landing log
    /// says what each take would have written. The decoder, the coordinator, shaping, the store
    /// and the pill are the real ones. The journeys open no window, so they run with a
    /// full-screen app in front: they read the pill, which shows over every Space, the landing
    /// log, and the count of stored takes the app writes. Most journeys turn Tap to start and
    /// stop off, so a double tap is the lock gesture; the `aTap` and `aToggled` ones keep it on,
    /// as it is by default, so a tap locks a take and the next tap stops it.
    @Suite @MainActor struct Hotkey {
        /// What every take hears.
        static let heard = "hello there"

        /// Launches with hold to talk, or with Tap to start and stop on when `tapsToToggle`.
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

        /// The take's text as it landed, without the paste's spacing.
        static func landed(_ app: AppSession) -> String? {
            app.landings.first?.trimmingCharacters(in: .whitespaces)
        }

        /// Waits until the store holds the fixture's takes and exactly one more, and says the
        /// one take landed is still the only one.
        static func storedOneTake(_ app: AppSession) async throws {
            let expected = app.fixture.takes.count + 1
            try await Wait.until("one take stored", timeout: .seconds(10)) {
                app.storedTakes == expected
            }
            #expect(app.landings.count == 1)
        }

        /// Locks with `gesture`, stops and lands one take, and waits until it is the only one
        /// landed.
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

        /// Escape on a locked take ends it with nothing kept. The take after it lands and is
        /// stored alone, which says the Escape was read and stored nothing.
        @Test func escapeOnALockedTakeStoresNothing() async throws {
            try await Self.withTakes { app in
                app.keys(.doubleTap)
                try await app.waitForLock()
                app.keys(.escape)
                try await Wait.until("the lock badge to go") { app.pill?.showsLockBadge != true }
                try await app.waitForPillGone()
                #expect(app.landings.isEmpty)
                try await Self.lockedTake(app)
                try await Self.storedOneTake(app)
            }
        }

        /// The burst that stranded a locked take no press could stop (2026-11-11): a tap, a
        /// press another key abandons, then a double tap, all before the app reads any of it.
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

        /// A double tap and Escape in one burst: the Escape still reaches the take the double
        /// tap locked. The take after it lands and is stored alone.
        @Test func escapeInTheSameBurstAsTheDoubleTapStoresNothing() async throws {
            try await Self.withTakes { app in
                app.keys(.doubleTap, .escape)
                try await Self.lockedTake(app)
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

        /// Escape on a take a tap locked ends it with nothing kept. The tapped take after it
        /// lands and is stored alone, which says the Escape was read and stored nothing.
        @Test func escapeOnATappedTakeStoresNothing() async throws {
            try await Self.withTakes(tapsToToggle: true) { app in
                app.keys(.tap)
                try await app.waitForLock()
                app.keys(.escape)
                try await Wait.until("the lock badge to go") { app.pill?.showsLockBadge != true }
                try await app.waitForPillGone()
                #expect(app.landings.isEmpty)
                try await Self.lockedTake(app, lockingWith: .tap)
                try await Self.storedOneTake(app)
            }
        }

        /// Escape and a tap in one burst on a tapped take, before the app reads either: the
        /// Escape ends that take, and the tap locks a new one, as the key is up and the decoder
        /// idle after Escape. The next tap stops and lands the new take, and the pill then
        /// goes: had the Escape been lost, the burst's tap would have stopped the first take and
        /// the next tap left a new one locked.
        @Test func aToggledEscapeAndTapInOneBurstStartANewTake() async throws {
            try await Self.withTakes(tapsToToggle: true) { app in
                app.keys(.tap)
                try await app.waitForLock()
                app.keys(.escape, .tap)
                try await app.waitForLock()
                app.keys(.tap)
                try await Wait.until("the new take to land", timeout: .seconds(10)) {
                    app.landings.count == 1
                }
                try await app.waitForPillGone()
                try await Self.storedOneTake(app)
            }
        }

        /// Another key while the key is still down on the tap that locked, as for Command C,
        /// abandons that take: nothing lands or is stored. With the key up a locked take hears
        /// no other key, so this is the only way to abandon one. The tapped take after it lands
        /// and is stored alone, and the pill then goes: had the other key been lost, the first
        /// take would have stayed locked, its tap would have landed it, and the next tap left a
        /// new one locked.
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
