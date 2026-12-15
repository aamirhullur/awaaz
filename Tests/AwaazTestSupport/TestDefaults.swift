import Foundation
import Synchronization

// ADR 0013 D107
// ADR 0013 D391
public final class TestDefaults: UserDefaults, @unchecked Sendable {
    public let name: String

    private static let open = Mutex(Set<String>())
    private static let sweepsAtExit: Void = { atexit { TestDefaults.sweep() } }()

    public init() {
        _ = Self.sweepsAtExit
        let name = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        self.name = name
        Self.open.withLock { _ = $0.insert(name) }
        super.init(suiteName: name)!
    }

    public var file: String { name + ".plist" }

    // ADR 0013 D442
    public override func set(_ value: Any?, forKey defaultName: String) {
        super.set(value, forKey: defaultName)
        synchronize()
    }

    deinit {
        Self.open.withLock { _ = $0.remove(name) }
        Self.remove(name)
    }

    static func remove(_ name: String) {
        let defaults = UserDefaults(suiteName: name)
        defaults?.removePersistentDomain(forName: name)
        defaults?.synchronize()
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }

    static func sweep() {
        for name in open.withLock({ $0 }) { remove(name) }
    }
}
