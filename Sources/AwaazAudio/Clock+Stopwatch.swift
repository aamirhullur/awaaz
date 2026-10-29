extension Clock where Duration == Swift.Duration {
    /// Starts counting on this clock now; each call of the result reads the time since. An
    /// injected `any Clock<Duration>` cannot subtract its instants, which it holds only as
    /// existentials; this keeps them inside the clock's own type.
    public func stopwatch() -> @Sendable () -> Swift.Duration {
        let start = now
        return { start.duration(to: self.now) }
    }
}
