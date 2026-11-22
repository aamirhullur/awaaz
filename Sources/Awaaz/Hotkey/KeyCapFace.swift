import AwaazCore

struct KeyCapFace: Hashable {
    let symbol: String?
    let label: String
    let spoken: String
}

extension Hotkey.Modifier {
    var capSymbol: String {
        switch self {
        case .fn: Brand.Symbol.onboardingFnKey
        case .control: "control"
        case .option: Brand.Symbol.onboardingOptionKey
        case .shift: "shift"
        case .command: "command"
        }
    }

    var face: KeyCapFace {
        KeyCapFace(symbol: capSymbol, label: rawValue, spoken: name)
    }
}

extension Hotkey.ModifierKey {
    var face: KeyCapFace {
        KeyCapFace(symbol: modifier.capSymbol, label: modifier.rawValue, spoken: name)
    }
}

extension Hotkey {
    // ADR 0004 D11
    var faces: [KeyCapFace] {
        switch self {
        case .modifierKeys(let keys): keys.sorted().map(\.face)
        case .keyCombo(_, let key, let modifiers):
            modifiers.sorted().map(\.face) + [KeyCapFace(symbol: nil, label: key, spoken: key)]
        }
    }
}
