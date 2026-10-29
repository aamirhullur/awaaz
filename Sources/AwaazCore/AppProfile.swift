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
            "com.apple.Terminal",  // verified locally, 2026-09-22
            // iTerm2, verified from iTerm2 3.7.3's published Info.plist, 2026-09-24
            "com.googlecode.iterm2",
            "com.mitchellh.ghostty",  // verified locally, 2026-09-22
            "com.cmuxterm.app",  // verified locally from CMUX_BUNDLE_ID and cmux.app, 2026-09-22
            // Warp, verified from Warp's Known issues help article, 2026-10-04; the prefix
            // catches its Preview build.
            "dev.warp.Warp-Stable",
            "dev.warp.*",
            // kitty, verified from kitty's setup.py, 2026-10-04; the prefix catches its quick
            // access terminal (net.kovidgoyal.kitty-quick-access).
            "net.kovidgoyal.kitty",
            "net.kovidgoyal.*",
            // Alacritty, verified from Alacritty's published Info.plist, 2026-10-04
            "org.alacritty",
            // WezTerm, verified from WezTerm's published Info.plist, 2026-10-04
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
            // Slack, verified from Slack's Manage desktop app configurations help article,
            // 2026-09-24; the prefix catches its other builds.
            "com.tinyspeck.slackmacgap",
            "com.tinyspeck.*",
            "com.apple.MobileSMS",  // Messages, verified locally, 2026-09-22
            "com.hnc.Discord",  // verified locally, 2026-09-22
            "net.whatsapp.WhatsApp",  // verified locally, 2026-09-22
            // Telegram for macOS, verified from Telegram 12.10's published Info.plist, 2026-09-24
            "ru.keepcoder.Telegram",
            // Telegram Desktop from the Mac App Store (Telegram Lite), verified from its Mac App
            // Store listing, 2026-09-24
            "org.telegram.desktop",
            // Telegram Desktop downloaded from telegram.org, verified from tdesktop's
            // Telegram/CMakeLists.txt, 2026-09-24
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
            "com.apple.mail",  // verified locally, 2026-09-22
            // Spark, verified from Spark 3.31.1's published Info.plist, 2026-09-24; the prefix
            // catches the Mac App Store build (com.readdle.SparkDesktop.appstore) and Spark
            // Classic (com.readdle.smartemail-Mac), verified from their listings, 2026-09-24.
            "com.readdle.SparkDesktop",
            "com.readdle.*",
            // Superhuman, verified from Superhuman 1041.0.61's published Info.plist, 2026-09-24
            "com.superhuman.electron",
            // Mimestream, verified from Mimestream 1.10.8's published Info.plist, 2026-09-24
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
            "com.apple.Notes",  // verified locally, 2026-09-22
            "com.apple.iWork.Pages",  // verified locally, 2026-09-22
            // Obsidian, verified from Obsidian 1.13.7's published Info.plist, 2026-09-24
            "md.obsidian",
            // Craft, verified from Craft 3.6.8's published Info.plist, 2026-09-24
            "com.lukilabs.lukiapp",
            "notion.id",  // verified locally, 2026-09-22
            // Bear, verified from its Mac App Store listing, 2026-09-24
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
