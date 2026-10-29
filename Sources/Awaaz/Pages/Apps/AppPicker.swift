import AppKit
import UniformTypeIdentifiers

/// Picks an application on this Mac with an open panel in /Applications, for the Apps page's Add
/// an app and a profile's apps table.
enum AppPicker {
    /// The picked app's bundle id and Finder name, or nil when the panel is cancelled or the
    /// bundle has no id.
    static func pick() -> (bundleID: String, name: String)? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url,
            let bundleID = Bundle(url: url)?.bundleIdentifier
        else { return nil }
        return (bundleID, ProfileApp.displayName(of: url))
    }
}
