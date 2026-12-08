import AppKit
import UniformTypeIdentifiers

enum AppPicker {
    static func pick(then picked: @escaping (_ bundleID: String, _ name: String) -> Void) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Add"
        // ADR 0012 D69
        ModalLoop.choose(panel) { url in
            guard let url, let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
            picked(bundleID, ProfileApp.displayName(of: url))
        }
    }
}
