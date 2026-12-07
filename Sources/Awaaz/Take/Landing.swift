import AppKit
import AwaazCore

struct FrontApp: Equatable {
    let pid: pid_t
    let bundleID: String?
    let name: String?
    // ADR 0005 D13
    let url: URL?

    init(pid: pid_t, bundleID: String?, name: String?, url: URL? = nil) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
        self.url = url
    }

    @MainActor static func now() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else {
            return nil
        }
        return FrontApp(
            pid: app.processIdentifier, bundleID: app.bundleIdentifier, name: app.localizedName,
            url: app.bundleURL)
    }
}
