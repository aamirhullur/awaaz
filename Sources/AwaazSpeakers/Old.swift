import Synchronization

enum Old {
    struct Setting {
        var linkage = false
        var reconstruction = false
        var slackScale: Float = 1
        var times: [String: Duration] = [:]
    }

    static let setting = Mutex(Setting())

    static var linkage: Bool {
        get { setting.withLock { $0.linkage } }
        set { setting.withLock { $0.linkage = newValue } }
    }
    static var reconstruction: Bool {
        get { setting.withLock { $0.reconstruction } }
        set { setting.withLock { $0.reconstruction = newValue } }
    }
    static var slackScale: Float {
        get { setting.withLock { $0.slackScale } }
        set { setting.withLock { $0.slackScale = newValue } }
    }
    static var times: [String: Duration] {
        get { setting.withLock { $0.times } }
        set { setting.withLock { $0.times = newValue } }
    }

    static func time<T>(_ stage: String, _ work: () throws -> T) rethrows -> T {
        let began = ContinuousClock.now
        defer { times[stage] = ContinuousClock.now - began }
        return try work()
    }
}
