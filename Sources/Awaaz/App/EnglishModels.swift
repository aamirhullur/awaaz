import AwaazParakeet
import Foundation

/// Where this build's English model is, and where a download puts it. The bundle's copy wins;
/// else the one downloaded into the data folder's models folder; else, in a build made to
/// download it (script/build.sh with AWAAZ_BUNDLE_MODELS=0), the app downloads it and Apple's
/// recognizer hears English until it is ready.
nonisolated enum EnglishModels {
    /// The Info.plist key script/build.sh sets in a build that downloads the model.
    static let downloadsKey = "AwaazDownloadsModels"

    /// Whether this build gets its English model by download rather than in the bundle. A build
    /// made with AWAAZ_NO_MODELS=1 does neither, and Apple's recognizer hears every take.
    static let downloads = Bundle.main.object(forInfoDictionaryKey: downloadsKey) as? Bool ?? false

    /// The models folder in the flavor's data folder, never Caches, which macOS purges; an E2E
    /// run's lives in its throwaway folder.
    static var folder: URL {
        if let root = E2EMode.root {
            return root.appending(path: "models", directoryHint: .isDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: AppFlavor.current.dataFolderName)
            .appending(path: "models", directoryHint: .isDirectory)
    }

    /// Where the model is at this moment.
    static func locate() -> ModelLocation {
        ModelLocation.locate(
            bundled: ModelLocation.bundledDirectory(), downloads: folder, archive: .english)
    }

    /// Where the model was as the app launched.
    static let atLaunch = locate()

    /// The recognizer for the model as the app launched, nil until one is downloaded.
    static let recognizer: UnifiedRecognizer? =
        switch atLaunch {
        case .bundled: UnifiedRecognizer.bundled
        case .downloaded(let directory): UnifiedRecognizer(modelsDirectory: directory)
        case .missing: nil
        }

    /// A downloader for this build's model from its source into `folder`.
    static func downloader() -> ModelDownloader {
        ModelDownloader(
            archive: .english, source: ModelSource.url(for: .english), folder: folder)
    }
}
