import Foundation

// ADR 0014 D99
/// Where the app fetches a model archive: the pinned release URL, unless the environment or defaults name another.
public enum ModelSource {
    /// The environment variable that overrides the source.
    public static let environmentKey = "AWAAZ_MODEL_URL"
    /// The defaults key that overrides the source.
    public static let defaultsKey = "modelSourceURL"

    /// The URL to fetch `archive` from: the environment first, then the defaults, then the pin.
    public static func url(
        for archive: ModelArchive,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> URL {
        let overrides = [environment[environmentKey], defaults.string(forKey: defaultsKey)]
        for case let text? in overrides {
            if let url = URL(string: text), url.scheme != nil { return url }
        }
        return archive.url
    }
}
