import AwaazCore
import AwaazStore
import AwaazTestSupport
import Foundation
import Observation
import Testing

@testable import Awaaz

// ADR 0007 D124
@MainActor @Suite struct HousekeeperTests {
    @Observable final class Use {
        var takes = false
        var app = false
    }

    struct Rig {
        let clock = TestClock()
        let use = Use()
        let store: TakeStore
        let leftover: URL
        let housekeeper: Housekeeper

        var isDone: Bool { !FileManager.default.fileExists(atPath: leftover.path()) }

        func advance(_ duration: Duration) async {
            await clock.advance(by: duration)
        }
    }

    func withRig(_ body: (Rig) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-housekeeper-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let custody = InMemoryKeyCustody()
        try TakeStore(directory: directory, custody: custody).close()
        let leftover = directory.appending(path: "takes/\(UUID().uuidString).m4a.enc")
        try Data("left".utf8).write(to: leftover)
        let store = try TakeStore(directory: directory, custody: custody)
        let clock = TestClock()
        let housekeeper = Housekeeper(clock: clock)
        let use = Use()
        housekeeper.takesHold = { use.takes }
        housekeeper.appInUse = { use.app }
        try await body(
            Rig(clock: clock, use: use, store: store, leftover: leftover, housekeeper: housekeeper))
        housekeeper.stop()
        await housekeeper.work?.value
    }

    static func quietEnds(_ rig: Rig) async -> Bool {
        let due = rig.clock.now.advanced(by: Housekeeper.quiet)
        return await eventually { rig.clock.deadlines.contains(due) }
    }

    @Test func waitsUntilTheAppHasBeenQuiet() async throws {
        try await withRig { rig in
            var reloads = 0
            rig.housekeeper.removed = { reloads += 1 }
            rig.housekeeper.keep(rig.store)
            #expect(await Self.quietEnds(rig))
            await rig.advance(Housekeeper.quiet - .seconds(1))
            #expect(rig.housekeeper.work == nil)
            await rig.advance(.seconds(1))
            #expect(await eventually { rig.isDone && reloads == 1 })
            #expect(await eventually { rig.clock.sleeping == 0 })
        }
    }

    @Test(arguments: [true, false]) func useStartsTheWaitAgain(byATake: Bool) async throws {
        try await withRig { rig in
            rig.housekeeper.keep(rig.store)
            #expect(await Self.quietEnds(rig))
            await rig.advance(.seconds(20))
            if byATake { rig.use.takes = true } else { rig.use.app = true }
            #expect(await eventually { rig.clock.sleeping == 1 })
            await rig.advance(Housekeeper.quiet * 3)
            #expect(rig.housekeeper.work == nil)
            if byATake { rig.use.takes = false } else { rig.use.app = false }
            #expect(await Self.quietEnds(rig))
            await rig.advance(Housekeeper.quiet)
            #expect(await eventually { rig.isDone })
        }
    }

    @Test func anAppInUseAllDayStillGetsItDone() async throws {
        try await withRig { rig in
            rig.use.app = true
            rig.housekeeper.keep(rig.store)
            #expect(await eventually { rig.clock.sleeping == 1 })
            await rig.advance(Housekeeper.patience)
            #expect(await eventually { rig.isDone })
        }
    }

    @Test func aTakeHoldsItEvenPastItsPatienceAndItGoesOnRightAfter() async throws {
        try await withRig { rig in
            rig.use.app = true
            rig.use.takes = true
            rig.housekeeper.keep(rig.store)
            #expect(await eventually { rig.clock.sleeping == 1 })
            await rig.advance(Housekeeper.patience)
            #expect(rig.housekeeper.work == nil)
            rig.use.takes = false
            #expect(await eventually { rig.isDone })
        }
    }

    @Test func stoppedBeforeItStartsItLeavesTheFilesToTheNextLaunch() async throws {
        try await withRig { rig in
            rig.housekeeper.keep(rig.store)
            #expect(await Self.quietEnds(rig))
            rig.housekeeper.stop()
            #expect(await eventually { rig.clock.sleeping == 0 })
            #expect(rig.housekeeper.work == nil)
            #expect(!rig.isDone)
        }
    }

    @Test func theAppsTakesAndMeetingsHoldIt() async throws {
        try await withRig { rig in
            let app = AppState(
                offscreen: rig.store, defaults: TestDefaults(),
                storeDirectory: rig.store.directory)
            #expect(!app.housekeeper.takesHold())
            app.coordinator.line.takesHold = true
            #expect(app.housekeeper.takesHold())
            app.coordinator.line.takesHold = false
            #expect(!app.housekeeper.takesHold())
            #expect(!app.housekeeper.appInUse())
        }
    }
}
