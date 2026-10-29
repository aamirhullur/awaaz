extension Duration {
    /// The duration in seconds, for clocks that count in `TimeInterval`.
    nonisolated var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    /// The duration in whole milliseconds, for the startup timings in the log.
    nonisolated var milliseconds: Int {
        Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000)
    }
}
