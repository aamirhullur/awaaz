import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz

// ADR 0013 D229
@Suite struct HangWatchdogTests {
    // ADR 0012 D52
    nonisolated final class StepTime: Sendable {
        private let uptime = Atomic<UInt64>(1_000_000_000)
        private let pauses = Atomic<Int>(0)
        // ADR 0012 D53
        private let woke = Atomic<Int64>(-1)
        private let gate = DispatchSemaphore(value: 0)

        var time: HangWatchdog.Time {
            HangWatchdog.Time(
                now: { DispatchTime(uptimeNanoseconds: self.uptime.load(ordering: .acquiring)) },
                pause: { _ in
                    self.pauses.add(1, ordering: .releasing)
                    self.gate.wait()
                },
                sinceWake: {
                    let woke = self.woke.load(ordering: .acquiring)
                    guard woke >= 0 else { return nil }
                    let now = Int64(self.uptime.load(ordering: .acquiring))
                    return .nanoseconds(now - woke)
                })
        }

        func wake() {
            woke.store(Int64(uptime.load(ordering: .acquiring)), ordering: .releasing)
        }

        var paused: Int { pauses.load(ordering: .acquiring) }

        func advance(by duration: Duration) {
            uptime.add(duration.nanoseconds, ordering: .releasing)
        }

        func check() async -> Bool {
            let paused = paused
            gate.signal()
            return await eventually { self.paused == paused + 1 }
        }

        func release() {
            gate.signal()
        }
    }

    private func drain(_ queue: DispatchQueue) async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    @Test func aBlockedMainThreadTriggersTheRestart() async throws {
        let fired = Atomic<Bool>(false)
        let queue = DispatchQueue(label: "watched")
        let steps = StepTime()
        let watchdog = HangWatchdog(
            stallLimit: .seconds(1), interval: .milliseconds(100), watching: queue,
            time: steps.time
        ) { _, _ in fired.store(true, ordering: .releasing) }
        watchdog.start()
        #expect(await eventually { steps.paused == 1 })
        await drain(queue)
        let blocked = DispatchSemaphore(value: 0)
        queue.async { blocked.wait() }
        steps.advance(by: .milliseconds(900))
        #expect(await steps.check())
        let early = fired.load(ordering: .acquiring)
        #expect(!early)
        steps.advance(by: .milliseconds(200))
        #expect(await steps.check())
        let didFire = fired.load(ordering: .acquiring)
        #expect(didFire)
        watchdog.stop()
        blocked.signal()
        steps.release()
    }

    // ADR 0012 D54
    @Test func aSilenceAcrossAWakeWaitsAgainFromTheWake() async throws {
        let fired = Atomic<Bool>(false)
        let queue = DispatchQueue(label: "watched")
        let steps = StepTime()
        let watchdog = HangWatchdog(
            stallLimit: .seconds(1), interval: .milliseconds(100), watching: queue,
            time: steps.time
        ) { _, _ in fired.store(true, ordering: .releasing) }
        watchdog.start()
        #expect(await eventually { steps.paused == 1 })
        await drain(queue)
        let blocked = DispatchSemaphore(value: 0)
        queue.async { blocked.wait() }
        steps.advance(by: .seconds(47))
        steps.wake()
        #expect(await steps.check())
        let acrossTheWake = fired.load(ordering: .acquiring)
        #expect(!acrossTheWake)
        steps.advance(by: .milliseconds(1100))
        #expect(await steps.check())
        let afterTheWake = fired.load(ordering: .acquiring)
        #expect(afterTheWake)
        watchdog.stop()
        blocked.signal()
        steps.release()
    }

    // ADR 0012 D55
    @Test func aWakeIsExcusedOnlyInsideTheSilenceAndOnce() {
        let second: UInt64 = 1_000_000_000
        let silent = 10 * second
        let now = 100 * second
        let inside = HangWatchdog.wakeToExcuse(
            sinceWake: .seconds(3), silent: silent, now: now, excused: nil)
        #expect(inside == 97 * second)
        let justBefore = HangWatchdog.wakeToExcuse(
            sinceWake: .milliseconds(10_500), silent: silent, now: now, excused: nil)
        #expect(justBefore != nil)
        let longBefore = HangWatchdog.wakeToExcuse(
            sinceWake: .seconds(60), silent: silent, now: now, excused: nil)
        #expect(longBefore == nil)
        let never = HangWatchdog.wakeToExcuse(
            sinceWake: nil, silent: silent, now: now, excused: nil)
        #expect(never == nil)
        let ahead = HangWatchdog.wakeToExcuse(
            sinceWake: .seconds(-5), silent: silent, now: now, excused: nil)
        #expect(ahead == nil)
        let again = HangWatchdog.wakeToExcuse(
            sinceWake: .seconds(3), silent: silent, now: now, excused: 97 * second + 400_000_000)
        #expect(again == nil)
    }

    // ADR 0012 D56
    @Test func theLastWakeIsInThePast() {
        if let sinceWake = HangWatchdog.sinceLastWake() {
            #expect(sinceWake >= .zero)
        }
    }

    @Test func anAnsweringMainThreadNeverTriggersIt() async throws {
        let fired = Atomic<Bool>(false)
        let queue = DispatchQueue(label: "watched")
        let steps = StepTime()
        let watchdog = HangWatchdog(
            stallLimit: .seconds(1), interval: .milliseconds(100), watching: queue,
            time: steps.time
        ) { _, _ in fired.store(true, ordering: .releasing) }
        watchdog.start()
        #expect(await eventually { steps.paused == 1 })
        for _ in 0..<10 {
            await drain(queue)
            steps.advance(by: .milliseconds(500))
            #expect(await steps.check())
        }
        let didFire = fired.load(ordering: .acquiring)
        #expect(!didFire)
        watchdog.stop()
        steps.release()
    }

    // ADR 0012 D57
    @Test func anAnswerAfterTheClockReadingIsNoSilence() {
        let now = DispatchTime(uptimeNanoseconds: 1_000_000_000)
        let later = DispatchTime(uptimeNanoseconds: 1_000_000_500)
        #expect(HangWatchdog.silentNanoseconds(since: later, now: now) == 0)
        let earlier = DispatchTime(uptimeNanoseconds: 400_000_000)
        #expect(HangWatchdog.silentNanoseconds(since: earlier, now: now) == 600_000_000)
    }
}

// ADR 0012 D58
@Suite struct WatchdogReportTests {
    private let second: UInt64 = 1_000_000_000

    @Test func aQuietAllowsOneEventPerSpan() {
        var quiet = Quiet(every: .seconds(5))
        let first = quiet.allows(at: 10 * second)
        #expect(first)
        let tooSoon = quiet.allows(at: 14 * second)
        #expect(!tooSoon)
        let afterTheQuiet = quiet.allows(at: 15 * second)
        #expect(afterTheQuiet)
    }

    // ADR 0012 D77
    @Test func aBusyReportWaitsForTheTakeAndTheMeeting() {
        var watch = BusyWatch()
        watch.hears(.take, true)
        watch.hears(.meeting, true)
        let duringBoth = watch.allows(at: 1)
        #expect(!duringBoth)
        watch.hears(.take, false)
        let duringTheMeeting = watch.allows(at: 2)
        #expect(!duringTheMeeting)
        watch.hears(.meeting, false)
        let after = watch.allows(at: 3)
        #expect(after)
        let soonAgain = watch.allows(at: 4)
        #expect(!soonAgain)
    }

    @Test func theFootprintIsLoggedHourlyUnderTheCeiling() {
        var watch = MemoryWatch()
        let normal: UInt64 = 1_400 << 20
        let first = watch.check(footprint: normal, at: 0)
        #expect(first == .log)
        let aMinuteOn = watch.check(footprint: normal, at: 60 * second)
        #expect(aMinuteOn == .quiet)
        let anHourOn = watch.check(footprint: normal, at: 3600 * second)
        #expect(anHourOn == .log)
    }

    @Test func aFootprintOverTheCeilingIsReportedOnceInSixHours() {
        var watch = MemoryWatch()
        let leaking = HangWatchdog.memoryCeiling + (1 << 20)
        let first = watch.check(footprint: leaking, at: 0)
        #expect(first == .overCeiling)
        let anHourOn = watch.check(footprint: leaking, at: 3600 * second)
        #expect(anHourOn == .quiet)
        let sixHoursOn = watch.check(footprint: leaking, at: 6 * 3600 * second)
        #expect(sixHoursOn == .overCeiling)
    }

    @Test func theFootprintCanBeRead() throws {
        let footprint = try #require(HangWatchdog.footprintBytes())
        #expect(footprint > 1 << 20)
    }
}
