import AppKit

enum ExportPanel {
    private(set) static var archive: Task<Void, Never>?

    static func exportAll(from history: HistoryModel) {
        guard archive == nil else { return }
        chooseFolder(
            message:
                "Choose where to save unencrypted takes, audio, meeting transcripts, dictionary and fixes."
        ) { folder in
            guard archive == nil else { return }
            archive = Task {
                await history.exportAll(to: folder)
                archive = nil
            }
        }
    }

    // ADR 0013 D65
    static func chooseFolder(
        message: String = "Choose where the takes are exported as JSON and m4a.",
        then chosen: @escaping (URL) -> Void
    ) {
        if let folder = E2EMode.exportFolder {
            return chosen(folder)
        }
        // ADR 0013 D35
        guard !E2EMode.staysInBackground else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = message
        NSApplication.shared.activate()
        // ADR 0012 D69
        ModalLoop.choose(panel) { url in
            if let url { chosen(url) }
        }
    }
}
