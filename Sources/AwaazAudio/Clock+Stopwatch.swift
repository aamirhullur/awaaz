extension Clock where Duration == Swift.Duration {
    // ADR 0013 D312
    /// Starts counting on this clock now; each call of the result reads the time since.
    public func stopwatch() -> @Sendable () -> Swift.Duration {
        let start = now
        return { start.duration(to: self.now) }
    }
}
