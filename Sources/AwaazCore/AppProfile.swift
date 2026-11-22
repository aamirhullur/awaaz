/// How dictation should read in one app: tone, list policy, rewrite depth and extra prompt text.
public struct AppProfile: Sendable, Equatable, Codable, Identifiable {
    /// The voice the writer leans toward where the speaker's wording leaves room.
    public enum Tone: String, Sendable, Equatable, Codable, CaseIterable {
        case plain
        case casual
        case neutral
        case professional
    }

    /// How far the writer may go beyond removing fillers and fixing punctuation.
    public enum RewriteLevel: String, Sendable, Equatable, Codable, CaseIterable {
        case light
        case standard
        case full
    }

    /// A stable identifier, such as "terminal".
    public var id: String
    /// The name shown in Settings.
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

    /// Chat apps: casual tone, never lists.
    public static let chat = AppProfile(
        id: "chat",
        name: "Chat",
        bundleIDs: [
            // ADR 0006 D24
            "com.tinyspeck.slackmacgap",
            "com.tinyspeck.*",
            "com.apple.MobileSMS",  // ADR 0006 D25
            "com.hnc.Discord",  // ADR 0006 D17
            "net.whatsapp.WhatsApp",  // ADR 0006 D17
            // ADR 0006 D26
            "ru.keepcoder.Telegram",
            // ADR 0006 D27
            "org.telegram.desktop",
            // ADR 0006 D28
            "com.tdesktop.Telegram",
        ],
        tone: .casual,
        allowsLists: false,
        rewriteLevel: .standard
    )

    /// Mail clients: professional tone, lists allowed.
    public static let mail = AppProfile(
        id: "mail",
        name: "Mail",
        bundleIDs: [
            "com.apple.mail",  // ADR 0006 D17
            // ADR 0006 D29
            "com.readdle.SparkDesktop",
            "com.readdle.*",
            // ADR 0006 D30
            "com.superhuman.electron",
            // ADR 0006 D31
            "com.mimestream.Mimestream",
        ],
        tone: .professional,
        allowsLists: true,
        rewriteLevel: .full
    )

    /// Notes and documents: neutral tone, lists allowed.
    public static let docs = AppProfile(
        id: "docs",
        name: "Docs",
        bundleIDs: [
            "com.apple.Notes",  // ADR 0006 D17
            "com.apple.iWork.Pages",  // ADR 0006 D17
            // ADR 0006 D32
            "md.obsidian",
            // ADR 0006 D33
            "com.lukilabs.lukiapp",
            "notion.id",  // ADR 0006 D17
            // ADR 0006 D34
            "net.shinyfrog.bear",
        ],
        tone: .neutral,
        allowsLists: true,
        rewriteLevel: .full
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

    /// The built-in profiles, the default last.
    public static let defaults: [AppProfile] = [.terminal, .chat, .mail, .docs, .default]
}
