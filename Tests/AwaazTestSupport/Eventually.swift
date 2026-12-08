import Dispatch

// ADR 0013 D319
public let realWorkGiveUp: Duration = .seconds(120)

// ADR 0013 D239
public func eventually(_ condition: () async -> Bool) async -> Bool {
    let real = ContinuousClock()
    let giveUp = real.now + realWorkGiveUp
    var pause = Duration.milliseconds(5)
    while real.now < giveUp {
        if await condition() { return true }
        try? await Task.sleep(for: pause)
        pause = min(pause * 2, .milliseconds(100))
    }
    return await condition()
}

// ADR 0013 D319
extension DispatchSemaphore {
    public func waitForRealWork() -> Bool {
        let giveUp = DispatchTimeInterval.seconds(Int(realWorkGiveUp.components.seconds))
        return wait(timeout: .now() + giveUp) == .success
    }
}
