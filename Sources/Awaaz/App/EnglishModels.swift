import AwaazCuts
import AwaazParakeet
import Foundation

// ADR 0014 D9
nonisolated enum EnglishModels {
    // ADR 0014 D10
    static let downloadsKey = "AwaazDownloadsModels"

    // ADR 0014 D11
    static let downloads = Bundle.main.object(forInfoDictionaryKey: downloadsKey) as? Bool ?? false

    // ADR 0019 D12
    static let cutter = CutTagger(locate: { CutTagger.installed(in: folder) })

    // ADR 0014 D12
    static var folder: URL {
        if let root = E2EMode.root {
            return root.appending(path: "models", directoryHint: .isDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: AppFlavor.current.dataFolderName)
            .appending(path: "models", directoryHint: .isDirectory)
    }

    static func locate() -> ModelLocation {
        ModelLocation.locate(
            bundled: ModelLocation.bundledDirectory(), downloads: folder, archive: .english)
    }

    static let atLaunch = locate()

    static let recognizer: UnifiedRecognizer? =
        switch atLaunch {
        case .bundled: UnifiedRecognizer.bundled
        case .downloaded(let directory): UnifiedRecognizer(modelsDirectory: directory)
        case .missing: nil
        }

    static func downloader() -> ModelDownloader {
        ModelDownloader(
            archive: .english, source: ModelSource.url(for: .english), folder: folder)
    }
}
