/// Polls a condition until it holds or the timeout passes; returns whether it held.
func eventually(
    timeout: Duration = .seconds(2), _ condition: @Sendable () -> Bool
) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
