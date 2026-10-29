import AppKit
import AwaazCore

/// The app in front at release: where a take may land when nothing has focus.
struct FrontApp: Equatable {
    let pid: pid_t
    let bundleID: String?
    let name: String?

    /// The app in front now, nil when it is awaaz itself.
    @MainActor static func now() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else {
            return nil
        }
        return FrontApp(
            pid: app.processIdentifier, bundleID: app.bundleIdentifier, name: app.localizedName)
    }
}
