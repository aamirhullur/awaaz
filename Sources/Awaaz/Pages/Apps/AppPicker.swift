import AppKit
import UniformTypeIdentifiers

enum AppPicker {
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
