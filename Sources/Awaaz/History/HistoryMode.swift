nonisolated enum HistoryMode: Equatable {
    case dictate
    case raw
    case rewrite

    var badge: String? {
        switch self {
        case .dictate: nil
        case .raw: "Raw"
        case .rewrite: "Rewrite"
        }
    }

    @MainActor var symbol: String? {
        switch self {
        case .dictate: nil
        case .raw: Brand.Symbol.rawMode
        case .rewrite: Brand.Symbol.rewriteMode
        }
    }
}
