import Testing

@testable import AwaazCore

@Suite struct AppProfileResolverTests {
    private let resolver = AppProfileResolver(profiles: AppProfile.defaults)

    private func profile(_ id: String, _ bundleIDs: [String]) -> AppProfile {
        AppProfile(
            id: id, name: id, bundleIDs: bundleIDs, tone: .neutral, allowsLists: true,
            rewriteLevel: .standard)
    }

    @Test("an exact bundle id wins")
    func exactMatch() {
        #expect(resolver.profile(for: "com.apple.Terminal").id == "terminal")
        #expect(resolver.profile(for: "com.cmuxterm.app").id == "terminal")
    }

    @Test(
        "the exact ids verified on 2026-09-24 resolve to their profiles",
        arguments: [
            ("com.tinyspeck.slackmacgap", "chat"),
            ("com.tdesktop.Telegram", "chat"),
            ("org.telegram.desktop", "chat"),
            ("ru.keepcoder.Telegram", "chat"),
            ("com.readdle.SparkDesktop", "mail"),
            ("com.readdle.SparkDesktop.appstore", "mail"),
            ("com.readdle.smartemail-Mac", "mail"),
            ("com.superhuman.electron", "mail"),
            ("com.mimestream.Mimestream", "mail"),
            ("com.googlecode.iterm2", "terminal"),
            ("md.obsidian", "docs"),
            ("com.lukilabs.lukiapp", "docs"),
            ("net.shinyfrog.bear", "docs"),
        ])
    func verifiedIDsResolve(bundleID: String, profileID: String) {
        #expect(resolver.profile(for: bundleID).id == profileID)
    }

    @Test(
        "the terminals verified on 2026-10-04 resolve to the terminal profile",
        arguments: [
            "dev.warp.Warp-Stable", "dev.warp.Warp-Preview", "net.kovidgoyal.kitty",
            "net.kovidgoyal.kitty-quick-access", "org.alacritty", "com.github.wez.wezterm",
        ])
    func verifiedTerminalsResolve(bundleID: String) {
        #expect(resolver.profile(for: bundleID).id == "terminal")
    }

    @Test("a wildcard entry matches by prefix")
    func wildcardPrefix() {
        #expect(resolver.profile(for: "com.tinyspeck.slackmacgap").id == "chat")
        #expect(resolver.profile(for: "com.readdle.SparkDesktop").id == "mail")
    }

    @Test("bundle ids compare case-insensitively")
    func caseInsensitive() {
        #expect(resolver.profile(for: "COM.APPLE.TERMINAL").id == "terminal")
        #expect(resolver.profile(for: "com.TinySpeck.slackmacgap").id == "chat")
    }

    @Test("an exact match beats a wildcard that also matches")
    func exactBeatsWildcard() {
        let resolver = AppProfileResolver(profiles: [
            profile("wild", ["com.apple.*"]),
            profile("exact", ["com.apple.mail"]),
        ])
        #expect(resolver.profile(for: "com.apple.mail").id == "exact")
        #expect(resolver.profile(for: "com.apple.Notes").id == "wild")
    }

    @Test("the longest wildcard prefix wins whatever the order", arguments: [true, false])
    func longestWildcardWins(shortFirst: Bool) {
        let short = profile("short", ["com.*"])
        let long = profile("long", ["com.apple.*"])
        let resolver = AppProfileResolver(profiles: shortFirst ? [short, long] : [long, short])
        #expect(resolver.profile(for: "com.apple.Notes").id == "long")
        #expect(resolver.profile(for: "com.example.app").id == "short")
    }

    @Test("a wildcard needs the whole prefix including its dot")
    func wildcardNeedsWholePrefix() {
        #expect(resolver.profile(for: "com.tinyspeckx.app").id == "default")
        #expect(resolver.profile(for: "com.tinyspeck").id == "default")
    }

    @Test(
        "nothing, an empty id and an unknown id fall back to the default",
        arguments: [
            nil, "", "org.example.unknown",
        ])
    func fallsBackToDefault(bundleID: String?) {
        #expect(resolver.profile(for: bundleID) == .default)
    }

    @Test("the default can be supplied")
    func customDefault() {
        let custom = profile("custom", [])
        let resolver = AppProfileResolver(profiles: [], default: custom)
        #expect(resolver.profile(for: "com.apple.Terminal") == custom)
        #expect(resolver.profile(for: nil) == custom)
    }

    @Test("the shipped profiles have distinct ids and bundle ids")
    func defaultsAreDistinct() {
        let ids = AppProfile.defaults.map(\.id)
        #expect(Set(ids).count == ids.count)
        let bundleIDs = AppProfile.defaults.flatMap(\.bundleIDs).map { $0.lowercased() }
        #expect(Set(bundleIDs).count == bundleIDs.count)
        #expect(AppProfile.defaults.last == .default)
        #expect(AppProfile.default.bundleIDs.isEmpty)
    }

    @Test("the shipped profiles carry the intended policies")
    func defaultsPolicies() {
        #expect(AppProfile.terminal.tone == .plain)
        #expect(!AppProfile.terminal.allowsLists)
        #expect(AppProfile.chat.tone == .casual)
        #expect(!AppProfile.chat.allowsLists)
        #expect(AppProfile.mail.allowsLists)
        #expect(AppProfile.docs.allowsLists)
        #expect(AppProfile.default.tone == .neutral)
    }

    @Test("every shipped bundle id resolves to its own profile", arguments: AppProfile.defaults)
    func shippedBundleIDsResolve(profile: AppProfile) {
        for pattern in profile.bundleIDs {
            let bundleID = pattern.hasSuffix("*") ? String(pattern.dropLast()) + "example" : pattern
            #expect(resolver.profile(for: bundleID) == profile)
        }
    }
}
