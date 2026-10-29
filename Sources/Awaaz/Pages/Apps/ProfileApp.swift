import AppKit

/// One app in a profile's table: its bundle id, the name to show, and where it is installed,
/// if it is.
struct ProfileApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    /// The app's bundle on this Mac; nil when it is not installed or the id is a `.*` prefix.
    let url: URL?

    var id: String { bundleID }

    /// Looks the app up on this Mac by its bundle id.
    init(bundleID: String) {
        let url =
            bundleID.hasSuffix("*")
            ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        self.bundleID = bundleID
        self.url = url
        name = url.map(Self.displayName(of:)) ?? Self.fallbackName(for: bundleID)
    }

    /// The icon Finder shows for the installed app.
    var icon: NSImage? {
        url == nil ? nil : AppIconLookup.icon(for: bundleID)
    }

    /// The name of an app that is not installed: the id's last component, and for a prefix
    /// such as `com.tinyspeck.*` the component before the star with every app under it.
    static func fallbackName(for bundleID: String) -> String {
        let components = bundleID.split(separator: ".").map(String.init)
        guard components.last == "*" else { return components.last ?? bundleID }
        let owner = components.dropLast().last ?? bundleID
        return "Every \(owner) app"
    }

    /// The name Finder shows for the bundle at `url`, without the .app extension.
    static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
