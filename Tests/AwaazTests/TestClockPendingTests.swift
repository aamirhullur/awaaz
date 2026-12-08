import AwaazTestSupport
import Testing

// ADR 0013 D390
@Suite struct TestClockPendingTests {
    static func waitForTheBell(on clock: TestClock) async {
        try? await clock.sleep(for: .seconds(7))
    }

    static func ringLater(on clock: TestClock) -> Task<Void, Never> {
        Task { await knock(on: clock) }
    }

    private static func knock(on clock: TestClock) async {
        try? await clock.sleep(for: .seconds(3))
    }

    @Test func aSleepInAPrivateFunctionNamesIt() async {
        let clock = TestClock()
        let task = Self.ringLater(on: clock)
        #expect(await eventually { clock.sleeping == 1 })
        #expect(
            clock.pending.first?.hasSuffix("set by AwaazTests.TestClockPendingTests.knock") == true,
            "\(clock.pending)")
        clock.stop()
        await task.value
    }

    static func ringSoon(on clock: TestClock) -> Task<Void, Never> {
        Task { try? await clock.sleep(for: .seconds(2)) }
    }

    @Test func aSleepInAClosureNamesTheFunctionAroundIt() async {
        let clock = TestClock()
        let task = Self.ringSoon(on: clock)
        #expect(await eventually { clock.sleeping == 1 })
        #expect(
            clock.pending.first?.hasSuffix("set by AwaazTests.TestClockPendingTests.ringSoon")
                == true,
            "\(clock.pending)")
        clock.stop()
        await task.value
    }

    @Test func aPendingSleepNamesHowFarOffItIsAndWhoStartedIt() async {
        let clock = TestClock()
        let task = Task { await Self.waitForTheBell(on: clock) }
        #expect(await eventually { clock.sleeping == 1 })
        let pending = clock.pending
        #expect(pending.count == 1)
        #expect(pending.first?.hasPrefix("due in 7.0 seconds, set by ") == true, "\(pending)")
        #expect(
            pending.first?.contains("TestClockPendingTests.waitForTheBell") == true, "\(pending)")
        clock.stop()
        await task.value
    }
}
