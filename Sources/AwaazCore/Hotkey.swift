/// The push-to-talk key: modifier keys pressed on their own, like Fn or Right Option, or an
/// ordinary key held with modifiers, like Command Shift D.
public enum Hotkey: Sendable, Hashable {
    /// Modifier keys alone, all down together. Each key is one side of the keyboard, so Right
    /// Option leaves Left Option to the app in front.
    case modifierKeys(Set<ModifierKey>)
    /// An ordinary key held with modifiers, either side of each, by its virtual key code and
    /// the name printed on it when it was recorded.
    case keyCombo(keyCode: Int, key: String, modifiers: Set<Modifier>)

    /// A modifier key, by the side of the keyboard it sits on.
    public enum ModifierKey: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
        case fn
        case leftControl, rightControl
        case leftOption, rightOption
        case leftShift, rightShift
        case leftCommand, rightCommand

        /// The modifier this key presses, either side.
        public var modifier: Modifier {
            switch self {
            case .fn: .fn
            case .leftControl, .rightControl: .control
            case .leftOption, .rightOption: .option
            case .leftShift, .rightShift: .shift
            case .leftCommand, .rightCommand: .command
            }
        }

        /// The side, for a name like Right Option; nil for Fn, which has one key.
        public var side: String? {
            switch self {
            case .fn: nil
            case .leftControl, .leftOption, .leftShift, .leftCommand: "Left"
            case .rightControl, .rightOption, .rightShift, .rightCommand: "Right"
            }
        }

        /// The name inside a sentence: Fn, Right Option.
        public var name: String {
            [side, modifier.name].compactMap(\.self).joined(separator: " ")
        }

        /// In the order macOS prints them.
        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.modifier == rhs.modifier
                ? (lhs.side ?? "") < (rhs.side ?? "") : lhs.modifier < rhs.modifier
        }
    }

    /// A modifier, either side of the keyboard.
    public enum Modifier: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
        case fn, control, option, shift, command

        /// The name inside a sentence.
        public var name: String {
            switch self {
            case .fn: "Fn"
            case .control: "Control"
            case .option: "Option"
            case .shift: "Shift"
            case .command: "Command"
            }
        }

        /// In the order macOS prints them: Fn, Control, Option, Shift, Command.
        public static func < (lhs: Self, rhs: Self) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }
    }

    /// Fn, the Globe key: the shipped key.
    public static let fnGlobe = Hotkey.modifierKeys([.fn])
    /// Right Option: Awaaz Dev's key, and the usual pick on a keyboard with no Fn.
    public static let rightOption = Hotkey.modifierKeys([.rightOption])

    /// Whether the key involves Fn, which macOS acts on by itself unless the Globe key is set to
    /// Do Nothing.
    public var usesFn: Bool {
        switch self {
        case .modifierKeys(let keys): keys.contains(.fn)
        case .keyCombo: false
        }
    }

    /// The keys one by one, as they are printed and in the order macOS prints them: `Fn`,
    /// `Right Option`, or `Command`, `Shift`, `D`.
    public var parts: [String] {
        switch self {
        case .modifierKeys(let keys): keys.sorted().map(\.name)
        case .keyCombo(_, let key, let modifiers): modifiers.sorted().map(\.name) + [key]
        }
    }

    /// The name inside a sentence: `Fn`, `Right Option`, `Command+Shift+D`.
    public var name: String {
        parts.joined(separator: "+")
    }

    /// A short stable form for the log: `fn`, `rightOption`, `command+shift+key2`.
    public var logName: String {
        switch self {
        case .modifierKeys(let keys): keys.sorted().map(\.rawValue).joined(separator: "+")
        case .keyCombo(let keyCode, _, let modifiers):
            (modifiers.sorted().map(\.rawValue) + ["key\(keyCode)"]).joined(separator: "+")
        }
    }
}

extension Hotkey: Codable {
    private enum CodingKeys: String, CodingKey {
        case modifierKeys, keyCode, key, modifiers
    }

    /// Builds before custom keys stored one of two names, which still decode.
    public init(from decoder: any Decoder) throws {
        if let legacy = try? decoder.singleValueContainer().decode(String.self) {
            switch legacy {
            case "fnGlobe": self = .fnGlobe
            case "rightOption": self = .rightOption
            default:
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "unknown key \(legacy)")
                )
            }
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let keyCode = try container.decodeIfPresent(Int.self, forKey: .keyCode) {
            self = .keyCombo(
                keyCode: keyCode, key: try container.decode(String.self, forKey: .key),
                modifiers: try container.decode(Set<Modifier>.self, forKey: .modifiers))
        } else {
            let keys = try container.decode(Set<ModifierKey>.self, forKey: .modifierKeys)
            guard !keys.isEmpty else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "no modifier keys"))
            }
            self = .modifierKeys(keys)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .modifierKeys(let keys):
            try container.encode(keys.sorted(), forKey: .modifierKeys)
        case .keyCombo(let keyCode, let key, let modifiers):
            try container.encode(keyCode, forKey: .keyCode)
            try container.encode(key, forKey: .key)
            try container.encode(modifiers.sorted(), forKey: .modifiers)
        }
    }
}
