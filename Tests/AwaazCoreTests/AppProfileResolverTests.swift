import Testing

@testable import AwaazCore

@Suite struct AppProfileResolverTests {
    private let resolver = AppProfileResolver(profiles: [.terminal])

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

    @Test("iTerm2, verified on 2026-09-24, resolves to the terminal profile")
    func verifiedITermResolves() {
        #expect(resolver.profile(for: "com.googlecode.iterm2").id == "terminal")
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
        #expect(resolver.profile(for: "dev.warp.Warp-Preview").id == "terminal")
        #expect(resolver.profile(for: "net.kovidgoyal.kitty-quick-access").id == "terminal")
    }

    @Test("bundle ids compare case-insensitively")
    func caseInsensitive() {
        #expect(resolver.profile(for: "COM.APPLE.TERMINAL").id == "terminal")
        #expect(resolver.profile(for: "Dev.Warp.Warp-Preview").id == "terminal")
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
        #expect(resolver.profile(for: "dev.warpx.app").id == "default")
        #expect(resolver.profile(for: "dev.warp").id == "default")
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

    @Test("the terminal profile lists each bundle id once and the default lists none")
    func builtInsAreDistinct() {
        let bundleIDs = AppProfile.terminal.bundleIDs.map { $0.lowercased() }
        #expect(Set(bundleIDs).count == bundleIDs.count)
        #expect(AppProfile.default.bundleIDs.isEmpty)
    }

    @Test("every bundle id the terminal profile lists resolves to it")
    func terminalBundleIDsResolve() {
        for pattern in AppProfile.terminal.bundleIDs {
            let bundleID = pattern.hasSuffix("*") ? String(pattern.dropLast()) + "example" : pattern
            #expect(resolver.profile(for: bundleID) == .terminal)
        }
    }
}
