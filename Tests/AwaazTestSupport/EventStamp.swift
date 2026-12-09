import Darwin

// ADR 0004 D87
public enum EventStamp: CaseIterable, Sendable {
    case hostTicks
    case nanoseconds

    public func at(uptime: Double) -> UInt64 {
        switch self {
        case .nanoseconds:
            return UInt64(uptime * 1e9)
        case .hostTicks:
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            return UInt64(uptime * 1e9 * Double(timebase.denom) / Double(timebase.numer))
        }
    }
}
