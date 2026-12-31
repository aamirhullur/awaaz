import Foundation
import os

/// Everything the person can change, with defaults, stored under one UserDefaults key.
public struct Settings: Sendable, Equatable, Codable {
    public typealias Hotkey = AwaazCore.Hotkey

    // ADR 0003 D181
    /// An app that keeps playing while a take mutes the others, by its main bundle id.
    public struct MuteException: Sendable, Equatable, Hashable, Codable {
        public var bundleID: String
        /// The app's name as it was added, for when it is no longer on this Mac.
        public var name: String

        public init(bundleID: String, name: String) {
            self.bundleID = bundleID
            self.name = name
        }
    }

    /// The call apps the old "Mute, except calls" choice kept playing; that choice becomes these exceptions.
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
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The UserDefaults key the whole struct is stored under.
    public static let defaultsKey = "awaaz.settings"

    public var hotkey: Hotkey
    /// Microphone uids in order of preference, for when devices come and go.
    public var microphonePriority: [String]
    // ADR 0011 D219
    /// The name each ranked microphone last had, by uid, for when it is not connected.
    public var microphoneNames: [String: String]
    // ADR 0003 D180
    /// Whether the microphone stays open for a few minutes after each take, so the next take hears the moment before its key went down.
    public var keepsMicrophoneReadyAfterTakes: Bool
    // ADR 0003 D179
    /// Whether other apps' audio is muted while dictating.
    public var mutesOtherAudio: Bool
    /// The apps that keep playing while the others are muted; kept while muting is off.
    public var neverMute: [MuteException]
    public var locale: Locale?
    /// Preview panel offsets keyed by screen identifier.
    public var previewPosition: [String: PreviewPosition]
    public var launchAtLogin: Bool
    /// How long a take and its audio stay in history before the app deletes them.
    public var keepTakes: TakeRetention
    // ADR 0007 D109
    /// How long a meeting's transcript stays before the app deletes it.
    public var keepMeetings: TakeRetention
    // ADR 0017 D35
    /// What Awaaz does when a call starts, by call app bundle id or, for a call in a browser, by service; a call missing here is asked about.
    public var callRules: [String: CallRule]
    // ADR 0017 D60
    /// The calendars no call is named from, by identifier; a calendar missing here is on.
    public var calendarsOff: Set<String>
    /// Whether each take's audio is kept in history alongside its text.
    public var saveAudio: Bool
    /// Whether Awaaz watches the text it pastes and learns from the person's fixes to it. Off, nothing reads a field after a paste.
    public var learnFromFixes: Bool
    /// With no text field focused at release, whether a take lands in the text field under the pointer in the app in front.
    public var landsWherePointed: Bool
    /// With nothing focused at release, whether a take lands in the box the app's takes usually go into, and whether those boxes are learned.
    public var remembersBoxes: Bool
    /// When a take finds nowhere to land, whether the next click into a text field drops it there.
    public var carriesToClick: Bool
    // ADR 0004 D70
    /// Whether a tap of the key starts a take and the next tap ends it, instead of holding it for as long as the take lasts.
    public var tapsToToggle: Bool
    /// Whether a long take is heard whole as it goes (the rolling pass, every 12 s), so its wait is no longer than a short one's.
    public var hearsLongTakesAsYouGo: Bool
    // ADR 0006 D45
    /// Whether a take reads the names and uncommon words in the front window as it starts, and a meeting those in its call app's window, and may write them over sound-alike words it heard.
    public var usesScreenWords: Bool
    // ADR 0010 D99
    /// The kinds of request programs on this Mac may make through the awaaz command and the socket in its data folder; with none, there is no socket.
    public var otherAppsMay: Set<Access>

    public init(
        hotkey: Hotkey = .fnGlobe,
        microphonePriority: [String] = [],
        microphoneNames: [String: String] = [:],
        keepsMicrophoneReadyAfterTakes: Bool = false,
        mutesOtherAudio: Bool = true,
        neverMute: [MuteException] = [],
        locale: Locale? = nil,
        previewPosition: [String: PreviewPosition] = [:],
        launchAtLogin: Bool = false,
        keepTakes: TakeRetention = .forever,
        keepMeetings: TakeRetention = .forever,
        callRules: [String: CallRule] = [:],
        calendarsOff: Set<String> = [],
        saveAudio: Bool = true,
        learnFromFixes: Bool = true,
        landsWherePointed: Bool = true,
        remembersBoxes: Bool = true,
        carriesToClick: Bool = true,
        tapsToToggle: Bool = true,
        hearsLongTakesAsYouGo: Bool = true,
        usesScreenWords: Bool = true,
        otherAppsMay: Set<Access> = []
    ) {
        self.hotkey = hotkey
        self.microphonePriority = microphonePriority
        self.microphoneNames = microphoneNames
        self.keepsMicrophoneReadyAfterTakes = keepsMicrophoneReadyAfterTakes
        self.mutesOtherAudio = mutesOtherAudio
        self.neverMute = neverMute
        self.locale = locale
        self.previewPosition = previewPosition
        self.launchAtLogin = launchAtLogin
        self.keepTakes = keepTakes
        self.keepMeetings = keepMeetings
        self.callRules = callRules
        self.calendarsOff = calendarsOff
        self.saveAudio = saveAudio
        self.learnFromFixes = learnFromFixes
        self.landsWherePointed = landsWherePointed
        self.remembersBoxes = remembersBoxes
        self.carriesToClick = carriesToClick
        self.tapsToToggle = tapsToToggle
        self.hearsLongTakesAsYouGo = hearsLongTakesAsYouGo
        self.usesScreenWords = usesScreenWords
        self.otherAppsMay = otherAppsMay
    }

    // ADR 0007 D36
    /// The stored settings, each value this build cannot read left at its default, or `fallback` when no settings are stored.
    public static func load(
        from defaults: UserDefaults, fallback: Settings = Settings()
    ) -> Settings {
        guard let object = defaults.object(forKey: defaultsKey) else { return fallback }
        guard var stored = object as? [String: Any] else {
            Log.core.error("stored settings are not a dictionary, using defaults")
            return fallback
        }
        if let kinds = stored["otherAppsMay"] as? [String] {
            stored["otherAppsMay"] = kinds.filter { Access(rawValue: $0) != nil }
        }
        var settings = Settings(olderKeysIn: stored)
        do {
            var values = try settings.propertyList()
            for (key, value) in stored {
                let known = values.updateValue(value, forKey: key)
                do {
                    let data = try PropertyListSerialization.data(
                        fromPropertyList: values, format: .binary, options: 0)
                    settings = try PropertyListDecoder().decode(Settings.self, from: data)
                } catch {
                    values[key] = known
                    Log.core.error("a stored setting is unreadable, using its default: \(error)")
                }
            }
        } catch {
            Log.core.error("settings could not be encoded: \(error)")
        }
        return settings
    }

    // ADR 0007 D38
    /// The defaults with what an older build's keys stand for.
    private init(olderKeysIn stored: [String: Any]) {
        self.init()
        // ADR 0007 D37
        if let days = stored["retentionDays"] as? Int {
            keepTakes = TakeRetention(legacyDays: days)
        }
        // ADR 0007 D36
        if let otherAudio = stored["otherAudio"] as? String {
            mutesOtherAudio = otherAudio != "keepPlaying"
            if otherAudio == "muteExceptCalls" { neverMute = Self.legacyCallApps }
        }
        // ADR 0010 D104
        if stored["answersOtherApps"] as? Bool == true { otherAppsMay = [.hearFiles] }
    }

    private func propertyList() throws -> [String: Any] {
        let data = try PropertyListEncoder().encode(self)
        return try PropertyListSerialization.propertyList(from: data, format: nil)
            as? [String: Any] ?? [:]
    }

    /// Stores these settings as a property list dictionary under `Settings.defaultsKey`.
    public func save(to defaults: UserDefaults) {
        do {
            defaults.set(try propertyList(), forKey: Self.defaultsKey)
        } catch {
            Log.core.error("settings could not be encoded: \(error)")
        }
    }
}
