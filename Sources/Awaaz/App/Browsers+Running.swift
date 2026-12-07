import AppKit
import AwaazCore

extension Browsers {
    // ADR 0005 D13
    static func contains(_ bundleID: String, pid: pid_t?) async -> Bool {
        if contains(bundleID) { return true }
        guard let pid, let app = NSRunningApplication(processIdentifier: pid)?.bundleURL else {
            return false
        }
        return await Blocking.run { contains(bundleID, at: app) }
    }
}
