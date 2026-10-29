import Foundation

/// How a take found its field when nothing had focus at release: the pill says which, and the
/// take keeps it for its line in Takes.
public enum Landing: Sendable, Equatable, Codable {
    /// The text field under the pointer.
    case pointed
    /// The box the app's takes usually go into.
    case remembered(app: String)
    /// The field clicked while the take was carried.
    case dropped(app: String)

    /// The pill's caption.
    public var caption: String {
        switch self {
        case .pointed: "Pasted where you pointed"
        case .remembered(let app): "Pasted in your usual \(app) box"
        case .dropped(let app): "Dropped in \(app)"
        }
    }

    /// The take's line in Takes, which says why it landed where nothing had focus.
    public var takesLine: String {
        switch self {
        case .pointed: "Nothing was focused, so it went into the text box under the pointer."
        case .remembered(let app):
            "Nothing was focused, so it went into the box your takes use in \(app)."
        case .dropped(let app):
            "Nothing was focused, so it was carried and dropped where you clicked in \(app)."
        }
    }
}
