import Testing

@testable import AwaazHotkey

@Suite struct EventClocksTests {
    static func appleSilicon(uptime: UInt64) -> EventClocks {
        EventClocks(
            ticks: uptime * 24_000_000, nanoseconds: uptime * 1_000_000_000, numer: 125,
            denom: 3)
    }

    let clocks = appleSilicon(uptime: 1000)

    @Test func aStampInHostTicksReadsOnTheUptimeClock() {
        #expect(clocks.uptime(of: 998 * 24_000_000) == 998)
    }

    @Test func aStampInNanosecondsReadsOnTheUptimeClock() {
        #expect(clocks.uptime(of: 998 * 1_000_000_000) == 998)
    }

    static let offClock: [UInt64] = [
        0, 989 * 1_000_000_000, 1000 * 1_000_000_000 + 1, 1000 * 24_000_000 + 1, .max,
    ]

    @Test(arguments: offClock)
    func aStampOnNeitherClockGetsNoTime(_ timestamp: UInt64) {
        #expect(clocks.uptime(of: timestamp) == nil)
    }

    @Test func aStampBothUnitsFitJustAfterBootGetsNoTime() {
        let early = Self.appleSilicon(uptime: 5)
        #expect(early.uptime(of: 4 * 24_000_000) == nil)
    }

    @Test func intelsOneUnitReadsEitherWay() {
        let intel = EventClocks(
            ticks: 1000 * 1_000_000_000, nanoseconds: 1000 * 1_000_000_000, numer: 1, denom: 1)
        #expect(intel.uptime(of: 998 * 1_000_000_000) == 998)
    }
}
