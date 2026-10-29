import AwaazCore

/// One key of the hotkey as the keyboard prints it: a modifier's glyph over its name, or an
/// ordinary key's own character.
struct KeyCapFace: Hashable {
    /// The SF Symbol of a modifier's glyph; nil for an ordinary key.
    let symbol: String?
    /// The word printed under the glyph, or the ordinary key's character or name.
    let label: String
    /// The name read out, with the side: Right Option.
    let spoken: String
}

extension Hotkey.Modifier {
    /// The modifier's glyph, as its key prints it.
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
    /// The keys one cap each, in the order macOS prints them.
    var faces: [KeyCapFace] {
        switch self {
        case .modifierKeys(let keys): keys.sorted().map(\.face)
        case .keyCombo(_, let key, let modifiers):
            modifiers.sorted().map(\.face) + [KeyCapFace(symbol: nil, label: key, spoken: key)]
        }
    }
}
