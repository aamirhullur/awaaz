import Foundation
import os

/// Everything the person can change, with defaults, stored under one UserDefaults key.
public struct Settings: Sendable, Equatable, Codable {
    /// The push-to-talk key.
    public typealias Hotkey = AwaazCore.Hotkey

    /// An app that keeps playing while a take mutes the others, by its main bundle id; its
    /// helper processes are matched through the app bundle they run from.
    public struct MuteException: Sendable, Equatable, Hashable, Codable {
        public var bundleID: String
        /// The app's name as it was added, for when it is no longer on this Mac.
        public var name: String

        public init(bundleID: String, name: String) {
            self.bundleID = bundleID
            self.name = name
        }
    }

    /// The call apps the old "Mute, except calls" choice kept playing; that choice becomes
    /// these exceptions.
    public static let legacyCallApps = [
        MuteException(bundleID: "us.zoom.xos", name: "zoom.us"),
        MuteException(bundleID: "com.microsoft.teams2", name: "Microsoft Teams"),
        MuteException(bundleID: "com.apple.FaceTime", name: "FaceTime"),
        MuteException(bundleID: "com.hnc.Discord", name: "Discord"),
        MuteException(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"),
        MuteException(bundleID: "Cisco-Systems.Spark", name: "Webex"),
    ]

    /// Where the preview panel sits on one screen, as an offset from bottom centre in points.
    public struct PreviewPosition: Sendable, Equatable, Codable {
        /// Horizontal offset from bottom centre.
        public var x: Double
        /// Vertical offset from bottom centre.
        public var y: Double

        /// Creates an offset.
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The UserDefaults key the whole struct is stored under.
    public static let defaultsKey = "awaaz.settings"

    /// The push-to-talk key.
    public var hotkey: Hotkey
    /// Microphone uids in order of preference, for when devices come and go.
    public var microphonePriority: [String]
    /// Whether the microphone stays open for a few minutes after each take, so the next take
    /// hears the moment before its key went down and a first word spoken with the press is
    /// whole. Off by default: an open microphone keeps coreaudiod busy and the indicator on.
    /// Renamed from `keepsMicrophoneReady` so the old always-open default stored by earlier
    /// builds does not carry over.
    public var keepsMicrophoneReadyAfterTakes: Bool
    /// Whether other apps' audio is muted while dictating. A video or music on the speakers
    /// reaches the microphone as loud as a voice and is typed as the take, so it is on by
    /// default (2026-10-26).
    public var mutesOtherAudio: Bool
    /// The apps that keep playing while the others are muted; kept while muting is off.
    public var neverMute: [MuteException]
    /// The recognition locale, or nil for the system one.
    public var locale: Locale?
    /// Whether the writing model stays resident between takes.
    public var keepWriterWarm: Bool
    /// Preview panel offsets keyed by screen identifier.
    public var previewPosition: [String: PreviewPosition]
    /// Whether the app starts at login.
    public var launchAtLogin: Bool
    /// How long a take and its audio stay in history before the app deletes them.
    public var keepTakes: TakeRetention
    /// Whether each take's audio is kept in history alongside its text.
    public var saveAudio: Bool
    /// Whether Awaaz watches the text it pastes and learns from the person's fixes to it. Off,
    /// nothing reads a field after a paste.
    public var learnFromFixes: Bool
    /// With no text field focused at release, whether a take lands in the text field under the
    /// pointer in the app in front.
    public var landsWherePointed: Bool
    /// With no text field focused at release, whether a take lands in the box the app's takes
    /// usually go into, and whether those boxes are learned at all.
    public var remembersBoxes: Bool
    /// When a take finds nowhere to land, whether the next click into a text field drops it
    /// there.
    public var carriesToClick: Bool
    /// Whether a tap of the key starts a take and the next tap ends it, instead of holding it
    /// for as long as the take lasts. On by default: Awaaz Dev ran it for weeks and it stayed
    /// (2026-10-27).
    public var tapsToToggle: Bool
    /// Whether a long take is heard whole as it goes (the rolling pass, every 12 s), so the
    /// wait after a long take is no longer than after a short one.
    public var hearsLongTakesAsYouGo: Bool
    /// Whether a take reads the names and uncommon words in the front window as it starts, and
    /// may write them over sound-alike words it heard. Nothing read is kept past the take.
    public var usesScreenWords: Bool

    /// Creates settings; every argument defaults to the shipped value.
    public init(
        hotkey: Hotkey = .fnGlobe,
        microphonePriority: [String] = [],
        keepsMicrophoneReadyAfterTakes: Bool = false,
        mutesOtherAudio: Bool = true,
        neverMute: [MuteException] = [],
        locale: Locale? = nil,
        keepWriterWarm: Bool = true,
        previewPosition: [String: PreviewPosition] = [:],
        launchAtLogin: Bool = false,
        keepTakes: TakeRetention = .forever,
        saveAudio: Bool = true,
        learnFromFixes: Bool = true,
        landsWherePointed: Bool = true,
        remembersBoxes: Bool = true,
        carriesToClick: Bool = true,
        tapsToToggle: Bool = true,
        hearsLongTakesAsYouGo: Bool = true,
        usesScreenWords: Bool = true
    ) {
        self.hotkey = hotkey
        self.microphonePriority = microphonePriority
        self.keepsMicrophoneReadyAfterTakes = keepsMicrophoneReadyAfterTakes
        self.mutesOtherAudio = mutesOtherAudio
        self.neverMute = neverMute
        self.locale = locale
        self.keepWriterWarm = keepWriterWarm
        self.previewPosition = previewPosition
        self.launchAtLogin = launchAtLogin
        self.keepTakes = keepTakes
        self.saveAudio = saveAudio
        self.learnFromFixes = learnFromFixes
        self.landsWherePointed = landsWherePointed
        self.remembersBoxes = remembersBoxes
        self.carriesToClick = carriesToClick
        self.tapsToToggle = tapsToToggle
        self.hearsLongTakesAsYouGo = hearsLongTakesAsYouGo
        self.usesScreenWords = usesScreenWords
    }

    /// Decodes leniently: a key missing from older stored settings takes its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Settings()
        // Leniently, so a key this build cannot read falls back to Fn and nothing else is lost.
        hotkey = (try? container.decodeIfPresent(Hotkey.self, forKey: .hotkey)) ?? defaults.hotkey
        microphonePriority =
            try container.decodeIfPresent([String].self, forKey: .microphonePriority)
            ?? defaults.microphonePriority
        keepsMicrophoneReadyAfterTakes =
            try container.decodeIfPresent(Bool.self, forKey: .keepsMicrophoneReadyAfterTakes)
            ?? defaults.keepsMicrophoneReadyAfterTakes
        // Leniently: a list or flag that does not decode takes its default rather than
        // throwing every other setting back to the defaults. Builds before the switch stored
        // one choice of three, which maps onto it.
        let legacyOtherAudio = try decoder.container(keyedBy: LegacyKeys.self)
            .decodeIfPresent(String.self, forKey: .otherAudio)
        mutesOtherAudio =
            (try? container.decodeIfPresent(Bool.self, forKey: .mutesOtherAudio))
            ?? legacyOtherAudio.map { $0 != "keepPlaying" } ?? defaults.mutesOtherAudio
        neverMute =
            (try? container.decodeIfPresent([MuteException].self, forKey: .neverMute))
            ?? (legacyOtherAudio == "muteExceptCalls" ? Self.legacyCallApps : defaults.neverMute)
        locale = try container.decodeIfPresent(Locale.self, forKey: .locale)
        keepWriterWarm =
            try container.decodeIfPresent(Bool.self, forKey: .keepWriterWarm)
            ?? defaults.keepWriterWarm
        previewPosition =
            try container.decodeIfPresent([String: PreviewPosition].self, forKey: .previewPosition)
            ?? defaults.previewPosition
        launchAtLogin =
            try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin)
            ?? defaults.launchAtLogin
        // Builds before the five choices stored days, which the nearest longer choice stands for.
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        let legacyDays = try legacy.decodeIfPresent(Int.self, forKey: .retentionDays)
        let legacyRetention = legacyDays.map(TakeRetention.init(legacyDays:))
        keepTakes =
            try container.decodeIfPresent(TakeRetention.self, forKey: .keepTakes)
            ?? legacyRetention ?? defaults.keepTakes
        saveAudio =
            try container.decodeIfPresent(Bool.self, forKey: .saveAudio) ?? defaults.saveAudio
        learnFromFixes =
            try container.decodeIfPresent(Bool.self, forKey: .learnFromFixes)
            ?? defaults.learnFromFixes
        landsWherePointed =
            (try? container.decodeIfPresent(Bool.self, forKey: .landsWherePointed))
            ?? defaults.landsWherePointed
        remembersBoxes =
            (try? container.decodeIfPresent(Bool.self, forKey: .remembersBoxes))
            ?? defaults.remembersBoxes
        carriesToClick =
            (try? container.decodeIfPresent(Bool.self, forKey: .carriesToClick))
            ?? defaults.carriesToClick
        tapsToToggle =
            (try? container.decodeIfPresent(Bool.self, forKey: .tapsToToggle))
            ?? defaults.tapsToToggle
        hearsLongTakesAsYouGo =
            (try? container.decodeIfPresent(Bool.self, forKey: .hearsLongTakesAsYouGo))
            ?? defaults.hearsLongTakesAsYouGo
        usesScreenWords =
            (try? container.decodeIfPresent(Bool.self, forKey: .usesScreenWords))
            ?? defaults.usesScreenWords
    }

    /// Keys older builds stored that no setting has now.
    private enum LegacyKeys: String, CodingKey {
        case retentionDays
        case otherAudio
    }

    /// The stored settings, or `fallback` when nothing valid is stored.
    public static func load(
        from defaults: UserDefaults, fallback: Settings = Settings()
    )
        -> Settings
    {
        guard let stored = defaults.object(forKey: defaultsKey) else { return fallback }
        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: stored, format: .binary, options: 0)
            return try PropertyListDecoder().decode(Settings.self, from: data)
        } catch {
            Log.core.error("stored settings are unreadable, using defaults: \(error)")
            return fallback
        }
    }

    /// Stores these settings as a property list dictionary under `Settings.defaultsKey`.
    public func save(to defaults: UserDefaults) {
        do {
            let data = try PropertyListEncoder().encode(self)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            defaults.set(plist, forKey: Self.defaultsKey)
        } catch {
            Log.core.error("settings could not be encoded: \(error)")
        }
    }
}
