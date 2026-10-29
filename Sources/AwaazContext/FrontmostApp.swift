import Darwin

/// The application that owns the frontmost window at hotkey down.
public struct FrontmostApp: Sendable, Equatable {
    public var bundleID: String?
    public var name: String?
    public var pid: pid_t

    public init(bundleID: String?, name: String?, pid: pid_t) {
        self.bundleID = bundleID
        self.name = name
        self.pid = pid
    }
}
