import AppKit

/// The icon Finder shows for an installed app, looked up by bundle id once per id: the take
/// detail redraws on every playback tick, and the Apps page draws the same apps in its list and
/// its table.
enum AppIconLookup {
    /// Icons by bundle id, nil for an app that is not on this Mac.
    private static var icons: [String: NSImage?] = [:]

    /// The app's icon, or nil when no app with `bundleID` is on this Mac.
    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let known = icons[bundleID] { return known }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false))
        }
        icons[bundleID] = icon
        return icon
    }
}
