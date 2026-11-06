import Foundation
import Synchronization
import Testing

@testable import Awaaz

/// The watchdog over a private queue standing in for the main one: blocking the real main
/// thread here would stall every other suite running beside it. Its time is a `StepTime` the
/// test moves, so a stall is a reading moved past the limit, not seconds of a blocked queue.
@Suite struct HangWatchdogTests {
    /// The watchdog's uptime and pause, both in the test's hands: the uptime moves only when
    /// the test moves it, and each pause holds the watchdog's thread until the test lets one
    /// check through.
    nonisolated final class StepTime: Sendable {
        private let uptime = Atomic<UInt64>(1_000_000_000)
        private let pauses = Atomic<Int>(0)
        /// The uptime the Mac last woke at, below zero when it has not slept.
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

        /// The Mac wakes now.
        func wake() {
            woke.store(Int64(uptime.load(ordering: .acquiring)), ordering: .releasing)
        }

        /// How many times the watchdog has paused so far.
        var paused: Int { pauses.load(ordering: .acquiring) }

        func advance(by duration: Duration) {
            uptime.add(duration.nanoseconds, ordering: .releasing)
        }

        /// Lets the paused watchdog make its check, and waits until it has paused again.
        func check() async -> Bool {
            let paused = paused
            gate.signal()
            return await eventually { self.paused == paused + 1 }
        }

        /// Lets a stopped watchdog's thread make its last check and end.
        func release() {
            gate.signal()
        }
    }

    /// Waits until `queue` has run everything sent to it so far, the watchdog's ping included.
    private func drain(_ queue: DispatchQueue) async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    /// A queue blocked past the limit makes the watchdog act; the app restarts there.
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

    /// A silence the Mac woke inside is the sleep, not a freeze; a queue still blocked once
    /// the limit has passed again after the wake triggers the restart.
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

    /// A wake is excused only when it falls inside the silence, a second either way, and only
    /// once.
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

    /// The kernel's wake time reads as a time in the past, on a Mac that has slept.
    @Test func theLastWakeIsInThePast() {
        if let sinceWake = HangWatchdog.sinceLastWake() {
            #expect(sinceWake >= .zero)
        }
    }

    /// A queue that answers never triggers it.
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

    /// An answer later than the check's clock reading counts as no silence; it once trapped
    /// on an unsigned subtraction and crashed the app (2026-10-22).
    @Test func anAnswerAfterTheClockReadingIsNoSilence() {
        let now = DispatchTime(uptimeNanoseconds: 1_000_000_000)
        let later = DispatchTime(uptimeNanoseconds: 1_000_000_500)
        #expect(HangWatchdog.silentNanoseconds(since: later, now: now) == 0)
        let earlier = DispatchTime(uptimeNanoseconds: 400_000_000)
        #expect(HangWatchdog.silentNanoseconds(since: earlier, now: now) == 600_000_000)
    }
}

/// The watchdog's quieter reports: a hitch line at most every few seconds, the footprint in
/// the log once an hour, and a leak reported once in six hours.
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

    @Test func aDurationReadsInNanoseconds() {
        #expect(Duration.milliseconds(250).nanoseconds == 250_000_000)
        #expect(Duration.seconds(6 * 3600).nanoseconds == 21_600 * second)
    }
}
