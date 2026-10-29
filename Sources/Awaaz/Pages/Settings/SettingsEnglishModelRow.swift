import SwiftUI

/// The English model in a build that downloads it: its progress, Ready, or Retry after a
/// failure. Hidden in a build that carries the model.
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

    private var size: String {
        download.byteCount.formatted(.byteCount(style: .file))
    }

    private var detail: String {
        switch download.phase {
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
            Button("Download") { appState.startEnglishDownload() }
                .buttonStyle(.awaazSmall)
                .accessibilityIdentifier("settings.models.english.download")
        case .downloading(let fraction):
            DownloadProgress(fraction: fraction)
        case .preparing:
            HStack(spacing: Brand.Spacing.xs) {
                ProgressView().controlSize(.small)
                Text("Preparing").foregroundStyle(Brand.Color.textSecondary)
            }
        case .failed:
            Button("Retry") { appState.startEnglishDownload() }
                .buttonStyle(.awaazSmall)
                .accessibilityIdentifier("settings.models.english.retry")
        }
    }
}
