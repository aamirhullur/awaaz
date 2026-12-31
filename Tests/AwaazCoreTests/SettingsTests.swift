import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazCore

@Suite struct SettingsTests {
    private let defaults = TestDefaults()

    @Test("the defaults are the shipped values")
    func shippedDefaults() {
        let settings = Settings()
        #expect(settings.hotkey == .fnGlobe)
        #expect(settings.microphonePriority.isEmpty)
        #expect(settings.locale == nil)
        #expect(settings.microphoneNames.isEmpty)
        #expect(settings.previewPosition.isEmpty)
        #expect(!settings.launchAtLogin)
        #expect(settings.keepTakes == .forever)
        #expect(settings.keepMeetings == .forever)
        #expect(settings.callRules.isEmpty)
        #expect(settings.calendarsOff.isEmpty)
        #expect(settings.saveAudio)
        #expect(settings.learnFromFixes)
        #expect(settings.mutesOtherAudio)
        #expect(settings.neverMute.isEmpty)
        #expect(settings.tapsToToggle)
        #expect(settings.hearsLongTakesAsYouGo)
        #expect(settings.otherAppsMay.isEmpty)
    }

    @Test("loading from an empty suite gives the fallback when one is passed")
    func loadEmptyWithFallback() throws {
        let fallback = Settings(hotkey: .rightOption)
        #expect(Settings.load(from: defaults, fallback: fallback) == fallback)
    }

    @Test("save then load round trips every field under one key")
    func roundTrip() throws {
        let settings = Settings(
            hotkey: .rightOption,
            microphonePriority: ["AppleUSBAudioEngine:Shure", "BuiltInMicrophoneDevice"],
            microphoneNames: ["AppleUSBAudioEngine:Shure": "USB Microphone"],
            mutesOtherAudio: false,
            neverMute: [.init(bundleID: "us.zoom.xos", name: "zoom.us")],
            locale: Locale(identifier: "en_GB"),
            previewPosition: ["display-1": .init(x: 40, y: -12.5)],
            launchAtLogin: true,
            keepTakes: .thirtyDays,
            keepMeetings: .sevenDays,
            callRules: ["us.zoom.xos": .always, "meet": .never],
            calendarsOff: ["calendar-home", "calendar-choir"],
            saveAudio: false,
            learnFromFixes: false,
            tapsToToggle: false,
            hearsLongTakesAsYouGo: false,
            otherAppsMay: [.hearFiles, .readTakes]
        )
        settings.save(to: defaults)
        #expect(Settings.load(from: defaults) == settings)
        let stored = defaults.dictionary(forKey: Settings.defaultsKey)
        #expect(
            (stored?["hotkey"] as? [String: Any])?["modifierKeys"] as? [String] == ["rightOption"])
        #expect(stored?["launchAtLogin"] as? Bool == true)
        #expect(stored?["keepTakes"] as? String == "thirtyDays")
        #expect(stored?["keepMeetings"] as? String == "sevenDays")
        #expect(
            stored?["callRules"] as? [String: String] == ["us.zoom.xos": "always", "meet": "never"])
        #expect(stored?["learnFromFixes"] as? Bool == false)
        #expect(stored?["mutesOtherAudio"] as? Bool == false)
        #expect(stored?["tapsToToggle"] as? Bool == false)
        #expect(
            (stored?["otherAppsMay"] as? [String]).map(Set.init) == ["hearFiles", "readTakes"])
        #expect(stored?["answersOtherApps"] == nil)
    }

    // ADR 0017 D35
    @Test func callRulesRoundTrip() throws {
        Settings(callRules: ["com.tinyspeck.slackmacgap": .always]).save(to: defaults)
        #expect(Settings.load(from: defaults).callRules == ["com.tinyspeck.slackmacgap": .always])
        var stored = defaults.dictionary(forKey: Settings.defaultsKey) ?? [:]
        stored["callRules"] = ["us.zoom.xos": "sometimes"]
        defaults.set(stored, forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).callRules.isEmpty)
    }

    // ADR 0017 D60
    @Test func damagedCalendarsOffKeepEveryOtherSetting() throws {
        Settings(
            hotkey: .rightOption, callRules: ["meet": .never], calendarsOff: ["calendar-home"],
            saveAudio: false
        ).save(to: defaults)
        var stored = defaults.dictionary(forKey: Settings.defaultsKey) ?? [:]
        stored["calendarsOff"] = 42
        defaults.set(stored, forKey: Settings.defaultsKey)
        #expect(
            Settings.load(from: defaults)
                == Settings(hotkey: .rightOption, callRules: ["meet": .never], saveAudio: false))
    }

    @Test("settings stored before other apps could ask keep other apps out")
    func otherAppsAreOutForOlderSettings() throws {
        defaults.set(["hotkey": "fnGlobe", "saveAudio": true], forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).otherAppsMay.isEmpty)
        defaults.set(
            ["hotkey": "fnGlobe", "answersOtherApps": "yes"], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.otherAppsMay.isEmpty)
        #expect(loaded.hotkey == .fnGlobe)
    }

    // ADR 0010 D104
    @Test("the one old switch on lets other apps hear files and nothing else")
    func theOldSwitchBecomesHearOnly() throws {
        defaults.set(["hotkey": "fnGlobe", "answersOtherApps": true], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.otherAppsMay == [.hearFiles])
        #expect(loaded.hotkey == .fnGlobe)
        loaded.save(to: defaults)
        let stored = defaults.dictionary(forKey: Settings.defaultsKey)
        #expect(stored?["answersOtherApps"] == nil)
        #expect(Settings.load(from: defaults).otherAppsMay == [.hearFiles])
        defaults.set(
            ["answersOtherApps": true, "otherAppsMay": ["readTakes"]],
            forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).otherAppsMay == [.readTakes])
        defaults.set(
            ["answersOtherApps": false, "otherAppsMay": ["readTakes", "flyToTheMoon"]],
            forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).otherAppsMay == [.readTakes])
    }

    @Test("unreadable stored settings fall back to the defaults")
    func unreadableStored() throws {
        defaults.set("not a dictionary", forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults) == Settings())
        defaults.set(["hotkey": 42], forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults) == Settings())
    }

    @Test("keys missing from older stored settings take their defaults")
    func missingKeysTakeDefaults() throws {
        defaults.set(["hotkey": "rightOption", "saveAudio": false], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded == Settings(hotkey: .rightOption, saveAudio: false))
    }

    @Test("settings stored before tap to toggle existed tap, and hear long takes as they go")
    func tapAndRollingAreOnForOlderSettings() throws {
        defaults.set(["hotkey": "fnGlobe", "saveAudio": true], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.tapsToToggle)
        #expect(loaded.hearsLongTakesAsYouGo)
    }

    @Test("settings stored before learning from fixes existed learn from fixes")
    func learningIsOnForOlderSettings() throws {
        defaults.set(
            ["hotkey": "fnGlobe", "retentionDays": 7, "saveAudio": true],
            forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).learnFromFixes)
    }

    @Test("settings stored before muting existed mute other audio, with no exceptions")
    func mutingIsOnForOlderSettings() throws {
        defaults.set(["hotkey": "fnGlobe", "saveAudio": true], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.mutesOtherAudio)
        #expect(loaded.neverMute.isEmpty)
    }

    @Test(
        "the three-way choice an older build stored becomes the switch and exceptions",
        arguments: [
            ("mute", true, [Settings.MuteException]()),
            ("muteExceptCalls", true, Settings.legacyCallApps),
            ("keepPlaying", false, [Settings.MuteException]()),
        ])
    func otherAudioChoiceMigrates(
        choice: String, mutes: Bool, neverMute: [Settings.MuteException]
    ) throws {
        defaults.set(
            ["hotkey": "rightOption", "otherAudio": choice], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.hotkey == .rightOption)
        #expect(loaded.mutesOtherAudio == mutes)
        #expect(loaded.neverMute == neverMute)
    }

    @Test("an unreadable exception list keeps every other setting")
    func badExceptionsKeepTheRest() throws {
        defaults.set(
            ["hotkey": "rightOption", "neverMute": "zoom", "mutesOtherAudio": false],
            forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.hotkey == .rightOption)
        #expect(!loaded.mutesOtherAudio)
        #expect(loaded.neverMute.isEmpty)
    }

    // ADR 0007 D36
    @Test("an unreadable value goes back to its default and every other setting stays")
    func oneUnreadableValueKeepsTheRest() throws {
        Settings(
            hotkey: .rightOption, microphonePriority: ["BuiltInMicrophoneDevice"],
            keepsMicrophoneReadyAfterTakes: true, mutesOtherAudio: false,
            neverMute: [.init(bundleID: "us.zoom.xos", name: "zoom.us")],
            locale: Locale(identifier: "en_GB"),
            previewPosition: ["display-1": .init(x: 40, y: -12.5)], launchAtLogin: true,
            keepTakes: .thirtyDays, keepMeetings: .sevenDays, callRules: ["meet": .never],
            calendarsOff: ["calendar-home"], saveAudio: false, learnFromFixes: false,
            landsWherePointed: false, remembersBoxes: false, carriesToClick: false,
            tapsToToggle: false, hearsLongTakesAsYouGo: false, usesScreenWords: false,
            otherAppsMay: [.hearFiles]
        ).save(to: defaults)
        let stored = try #require(defaults.dictionary(forKey: Settings.defaultsKey))
        for key in stored.keys.sorted() {
            var changed = stored
            changed[key] = nil
            defaults.set(changed, forKey: Settings.defaultsKey)
            let without = Settings.load(from: defaults)
            changed[key] = Data([1])
            defaults.set(changed, forKey: Settings.defaultsKey)
            #expect(Settings.load(from: defaults) == without, "\(key) took others with it")
        }
    }

    // ADR 0007 D36
    @Test("several unreadable values, an older build's among them, keep the rest")
    func severalUnreadableValuesKeepTheRest() throws {
        defaults.set(
            [
                "hotkey": "rightOption", "saveAudio": false, "keepTakes": "ninetyDays",
                "locale": 7, "otherAudio": 7, "retentionDays": "a week",
            ],
            forKey: Settings.defaultsKey)
        #expect(
            Settings.load(from: defaults) == Settings(hotkey: .rightOption, saveAudio: false))
    }

    @Test(
        "days an older build stored become the nearest choice that keeps as much",
        arguments: [
            (0, TakeRetention.forever), (7, .sevenDays), (30, .thirtyDays), (90, .forever),
            (1, .oneDay), (14, .thirtyDays),
        ])
    func legacyRetentionDays(days: Int, expected: TakeRetention) throws {
        defaults.set(["retentionDays": days], forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).keepTakes == expected)
        Settings.load(from: defaults).save(to: defaults)
        let stored = defaults.dictionary(forKey: Settings.defaultsKey)
        #expect(stored?["retentionDays"] == nil)
        #expect(stored?["keepTakes"] as? String == expected.rawValue)
    }

    @Test("a stored choice wins over the days an older build left")
    func keepTakesWinsOverLegacyDays() throws {
        defaults.set(
            ["retentionDays": 30, "keepTakes": "dontKeep"], forKey: Settings.defaultsKey)
        #expect(Settings.load(from: defaults).keepTakes == .dontKeep)
    }

    // ADR 0007 D109
    @Test("settings stored before meetings keep meetings for ever")
    func keepMeetingsDefaultsForOlderSettings() throws {
        defaults.set(["keepTakes": "sevenDays"], forKey: Settings.defaultsKey)
        let loaded = Settings.load(from: defaults)
        #expect(loaded.keepTakes == .sevenDays)
        #expect(loaded.keepMeetings == .forever)
    }

    @Test("keep takes for orders its choices by how long they keep")
    func retentionOrder() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(TakeRetention.forever.cutoff(now: now) == nil)
        #expect(TakeRetention.dontKeep.cutoff(now: now) == now)
        #expect(TakeRetention.oneDay.cutoff(now: now) == now.addingTimeInterval(-86_400))
        #expect(TakeRetention.sevenDays.isShorter(than: .thirtyDays))
        #expect(TakeRetention.thirtyDays.isShorter(than: .forever))
        #expect(TakeRetention.dontKeep.isShorter(than: .oneDay))
        #expect(!TakeRetention.forever.isShorter(than: .dontKeep))
        #expect(!TakeRetention.sevenDays.isShorter(than: .sevenDays))
    }
}
