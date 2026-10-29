import Foundation

/// Where the English model comes from in this build: the bundle's copy wins, then the one
/// downloaded into the app's data folder, else it is missing and the app downloads it.
public enum ModelLocation: Equatable, Sendable {
    /// Carried in the app bundle; nothing is ever downloaded.
    case bundled(URL)
    /// Downloaded, verified and unpacked into the models folder.
    case downloaded(URL)
    /// Not here yet: a build made with AWAAZ_BUNDLE_MODELS=0 before its download.
    case missing

    /// The model folder, nil while it is missing.
    public var directory: URL? {
        switch self {
        case .bundled(let url), .downloaded(let url): url
        case .missing: nil
        }
    }

    /// The model's location given the bundle's copy, if any, and the downloads folder.
    public static func locate(
        bundled: URL?, downloads: URL, archive: ModelArchive
    ) -> ModelLocation {
        if let bundled { return .bundled(bundled) }
        if let installed = ModelDownloader.installed(archive, in: downloads) {
            return .downloaded(installed)
        }
        return .missing
    }

    /// The bundle's copy of the model named `name`, in Resources/Models, nil in a build
    /// without it.
    public static func bundledDirectory(
        named name: String = UnifiedRecognizer.folderName, in bundle: Bundle = .main
    ) -> URL? {
        guard let resources = bundle.resourceURL else { return nil }
        let directory = resources.appending(path: "Models").appending(path: name)
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return nil
        }
        return directory
    }
}
