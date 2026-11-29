/// The data folder each installed Awaaz app keeps under Application Support, by bundle id.
public enum DataFolder: Sendable, CaseIterable {
    case awaaz
    case awaazDev

    /// The app's bundle id.
    public var bundleID: String {
        switch self {
        case .awaaz: "com.razah.awaaz"
        case .awaazDev: "com.razah.awaaz.dev"
        }
    }

    /// The folder's name under Application Support.
    public var name: String {
        switch self {
        case .awaaz: "Awaaz"
        case .awaazDev: "Awaaz Dev"
        }
    }

    /// The folder of the app with exactly this bundle id, or nil for any other app.
    public init?(bundleID: String) {
        guard let folder = Self.allCases.first(where: { $0.bundleID == bundleID }) else {
            return nil
        }
        self = folder
    }
}
