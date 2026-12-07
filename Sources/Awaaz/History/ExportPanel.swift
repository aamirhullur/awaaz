import AppKit

enum ExportPanel {
    private(set) static var archive: Task<Void, Never>?

    static func exportAll(from history: HistoryModel) {
        guard archive == nil,
            let folder = chooseFolder(
                message:
                    "Choose where to save unencrypted takes, audio, meeting transcripts, dictionary and fixes."
            )
        else { return }
        archive = Task {
            await history.exportAll(to: folder)
            archive = nil
        }
    }

    // ADR 0013 D65
    static func chooseFolder(
        message: String = "Choose where the takes are exported as JSON and m4a."
    ) -> URL? {
        if let folder = E2EMode.exportFolder {
            return folder
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = message
        // ADR 0013 D35
        if !E2EMode.staysInBackground {
            NSApplication.shared.activate()
        }
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}
