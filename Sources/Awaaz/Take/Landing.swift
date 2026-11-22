import AppKit
import AwaazCore

struct FrontApp: Equatable {
    let pid: pid_t
    let bundleID: String?
    let name: String?

    @MainActor static func now() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else {
            return nil
        }
        return FrontApp(
            pid: app.processIdentifier, bundleID: app.bundleIdentifier, name: app.localizedName)
    }
}
