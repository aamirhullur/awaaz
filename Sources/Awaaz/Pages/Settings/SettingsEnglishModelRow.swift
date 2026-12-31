import SwiftUI

struct SettingsEnglishModelRow: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        SettingRow("English", detail: Text(detail)) {
            status
        }
        .accessibilityIdentifier("settings.models.english")
    }

    private var download: EnglishDownload {
        appState.englishDownload
    }

    private var detail: String {
        let size = download.byteCount.formatted(.byteCount(style: .file))
        return switch download.phase {
        case .notNeeded, .ready: "Parakeet Unified, on this Mac."
        case .waiting: "Parakeet Unified, \(size), downloaded once."
        case .downloading, .preparing:
            "Parakeet Unified, \(size), downloaded once. English uses Apple's recogniser until then."
        case .failed(let reason): "\(reason) English uses Apple's recogniser until then."
        }
    }

    @ViewBuilder private var status: some View {
        switch download.phase {
        case .notNeeded, .ready:
            SuccessLabel("Ready")
        case .waiting:
            startButton("Download")
        case .downloading(let fraction):
            DownloadProgress(fraction: fraction)
        case .preparing:
            HStack(spacing: Brand.Spacing.xs) {
                ProgressView().controlSize(.small)
                Text("Preparing").foregroundStyle(Brand.Color.textSecondary)
            }
        case .failed:
            startButton("Retry")
        }
    }

    private func startButton(_ title: String) -> some View {
        Button(title) { appState.startEnglishDownload() }
            .buttonStyle(.awaazSmall)
            .accessibilityIdentifier("settings.models.english.\(title.lowercased())")
    }
}
