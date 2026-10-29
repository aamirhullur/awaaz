import AppKit

/// The folder chooser behind Export: one panel for the toolbar button and Export All.
enum ExportPanel {
    /// Asks for a folder; nil when the person cancels. An E2E run started with `--e2e-export`
    /// gets that folder without a panel, so the test drives no system panel.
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
