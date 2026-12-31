import AwaazCore

// ADR 0007 D54
struct StoredTakeMode: Codable, Equatable {
    enum Kind: String, Codable {
        case dictate
        case raw
        case rewrite
    }

    var kind: Kind
    var selection: String?

    var mode: TakeMode {
        switch kind {
        case .dictate: .dictate
        case .raw: .raw
        case .rewrite: .rewrite(selection: selection ?? "")
        }
    }
}

extension StoredTakeMode {
    init(_ mode: TakeMode) {
        switch mode {
        case .dictate: self.init(kind: .dictate)
        case .raw: self.init(kind: .raw)
        case .rewrite(let selection): self.init(kind: .rewrite, selection: selection)
        }
    }
}
