import AwaazCore

/// The stored and exported shape of a TakeMode: its kind, plus the selection for a rewrite.
struct StoredTakeMode: Codable, Equatable {
    enum Kind: String, Codable {
        case dictate
        case raw
        case rewrite
    }

    var kind: Kind
    var selection: String?

    init(_ mode: TakeMode) {
        switch mode {
        case .dictate:
            kind = .dictate
            selection = nil
        case .raw:
            kind = .raw
            selection = nil
        case .rewrite(let selection):
            kind = .rewrite
            self.selection = selection
        }
    }

    var mode: TakeMode {
        switch kind {
        case .dictate: .dictate
        case .raw: .raw
        case .rewrite: .rewrite(selection: selection ?? "")
        }
    }
}
