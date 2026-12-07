import AppKit
import AwaazCore

extension Browsers {
    // ADR 0005 D13
    static func contains(_ bundleID: String, at app: URL?) async -> Bool {
        if contains(bundleID) { return true }
        guard let app else { return false }
        return await Blocking.run { contains(bundleID, at: app) }
    }

    static func contains(_ bundleID: String, pid: pid_t?) async -> Bool {
        await contains(
            bundleID, at: pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL })
    }
}
