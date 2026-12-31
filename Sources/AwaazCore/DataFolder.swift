/// The data folder each installed Awaaz app keeps under Application Support, by bundle id.
public enum DataFolder: String, Sendable {
    case awaaz = "com.razah.awaaz"
    case awaazDev = "com.razah.awaaz.dev"

    public var bundleID: String { rawValue }

    /// The folder's name under Application Support.
    public var name: String {
        switch self {
        case .awaaz: "Awaaz"
        case .awaazDev: "Awaaz Dev"
        }
    }

    /// The folder of the app with exactly this bundle id, or nil for any other app.
    public init?(bundleID: String) {
        self.init(rawValue: bundleID)
    }
}
