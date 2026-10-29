/// How a take was produced; the badge on a history row shows raw and rewrite.
enum HistoryMode: Equatable {
    case dictate
    case raw
    case rewrite

    /// The badge text, or nil for a plain dictation.
    var badge: String? {
        switch self {
        case .dictate: nil
        case .raw: "Raw"
        case .rewrite: "Rewrite"
        }
    }

    /// The badge symbol from Brand.Symbol, or nil for a plain dictation.
    var symbol: String? {
        switch self {
        case .dictate: nil
        case .raw: Brand.Symbol.rawMode
        case .rewrite: Brand.Symbol.rewriteMode
        }
    }
}
