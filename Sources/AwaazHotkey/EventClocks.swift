import Darwin

// ADR 0004 D86
struct EventClocks: Equatable {
    static let window = 10.0

    let ticks: UInt64
    let nanoseconds: UInt64
    let numer: UInt32
    let denom: UInt32

    static func now() -> EventClocks {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return EventClocks(
            ticks: mach_absolute_time(), nanoseconds: clock_gettime_nsec_np(CLOCK_UPTIME_RAW),
            numer: timebase.numer, denom: timebase.denom)
    }

    func uptime(of timestamp: UInt64) -> Double? {
        let ticksWindow = Self.window * 1e9 * Double(denom) / Double(numer)
        let inTicks = Self.fits(timestamp, before: ticks, within: ticksWindow)
        let inNanoseconds = Self.fits(timestamp, before: nanoseconds, within: Self.window * 1e9)
        switch (inTicks, inNanoseconds) {
        case (true, false):
            return Double(timestamp) * Double(numer) / Double(denom) / 1e9
        case (false, true):
            return Double(timestamp) / 1e9
        case (true, true) where numer == denom:
            return Double(timestamp) / 1e9
        default:
            return nil
        }
    }

    private static func fits(_ stamp: UInt64, before now: UInt64, within span: Double) -> Bool {
        stamp <= now && Double(now - stamp) <= span
    }
}
