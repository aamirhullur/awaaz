import AppKit

enum ExportPanel {
    // ADR 0013 D65
    static func chooseFolder() -> URL? {
        if let folder = E2EMode.exportFolder {
            return folder
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = "Choose where the takes are exported as JSON and m4a."
        NSApplication.shared.activate()
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}
