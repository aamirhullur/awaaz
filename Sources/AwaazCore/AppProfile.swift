/// How dictation should read in one app: tone, list policy, rewrite depth and extra prompt text.
public struct AppProfile: Sendable, Equatable {
    /// The voice the writer leans toward where the speaker's wording leaves room.
    public enum Tone: Sendable, Equatable {
        case plain
        case casual
        case neutral
        case professional
    }

    /// How far the writer may go beyond removing fillers and fixing punctuation.
    public enum RewriteLevel: Sendable, Equatable {
        case light
        case standard
        case full
    }

    /// A stable identifier, such as "terminal".
    public var id: String
    /// The profile's name.
    public var name: String
    /// Bundle identifiers, exact or ending in `.*` to match a prefix such as `com.tinyspeck.*`.
    public var bundleIDs: [String]
    /// The tone the writer leans toward.
    public var tone: Tone
    /// Whether the writer may produce lists when the speaker clearly enumerates.
    public var allowsLists: Bool
    /// How far the writer may restructure.
    public var rewriteLevel: RewriteLevel
    /// Extra instructions appended to the system prompt, if any.
    public var prompt: String?

    /// Creates a profile.
    public init(
        id: String,
        name: String,
        bundleIDs: [String],
        tone: Tone,
        allowsLists: Bool,
        rewriteLevel: RewriteLevel,
        prompt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.bundleIDs = bundleIDs
        self.tone = tone
        self.allowsLists = allowsLists
        self.rewriteLevel = rewriteLevel
        self.prompt = prompt
    }
}

extension AppProfile {
    /// Terminals: plain tone, never lists, light edits so commands survive.
    public static let terminal = AppProfile(
        id: "terminal",
        name: "Terminal",
        bundleIDs: [
            "com.apple.Terminal",  // ADR 0006 D17
            // ADR 0006 D18
            "com.googlecode.iterm2",
            "com.mitchellh.ghostty",  // ADR 0006 D17
            "com.cmuxterm.app",  // ADR 0006 D19
            // ADR 0006 D20
            "dev.warp.Warp-Stable",
            "dev.warp.*",
            // ADR 0006 D21
            "net.kovidgoyal.kitty",
            "net.kovidgoyal.*",
            // ADR 0006 D22
            "org.alacritty",
            // ADR 0006 D23
            "com.github.wez.wezterm",
        ],
        tone: .plain,
        allowsLists: false,
        rewriteLevel: .light
    )

    /// Every other app: neutral tone, lists allowed on explicit enumeration.
    public static let `default` = AppProfile(
        id: "default",
        name: "Default",
        bundleIDs: [],
        tone: .neutral,
        allowsLists: true,
        rewriteLevel: .standard
    )
}
