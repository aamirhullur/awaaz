// ADR 0013 D319
public let realWorkGiveUp: Duration = .seconds(120)

// ADR 0013 D239
public func eventually(_ condition: () async -> Bool) async -> Bool {
    let real = ContinuousClock()
    let giveUp = real.now + realWorkGiveUp
    while real.now < giveUp {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await condition()
}
