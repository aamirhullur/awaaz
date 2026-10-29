import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct ProfilesModelTests {
    @Test(
        "the summary names the tone and the edit level",
        arguments: [
            (AppProfile.terminal, "Plain, light edits"),
            (.chat, "Casual, standard edits"),
            (.mail, "Professional, full edits"),
            (.docs, "Neutral, full edits"),
            (.default, "Neutral, standard edits"),
        ])
    func summary(profile: AppProfile, expected: String) {
        #expect(profile.summary == expected)
    }

    @Test func aNewProfileTakesTheFirstFreeID() {
        #expect(
            ProfilesModel.uniqueID(base: "new-profile", existing: ["terminal"]) == "new-profile")
        #expect(
            ProfilesModel.uniqueID(base: "new-profile", existing: ["new-profile"])
                == "new-profile-2")
        #expect(
            ProfilesModel.uniqueID(
                base: "new-profile", existing: ["new-profile", "new-profile-2", "new-profile-4"])
                == "new-profile-3")
    }

    @Test func aNewProfileIsNeutralStandardWithNoApps() {
        let ids = AppProfile.defaults.map(\.id) + ["new-profile"]
        let profile = ProfilesModel.newProfile(existing: ids)
        #expect(profile.id == "new-profile-2")
        #expect(profile.name == "New profile")
        #expect(profile.tone == .neutral)
        #expect(profile.rewriteLevel == .standard)
        #expect(profile.allowsLists)
        #expect(profile.bundleIDs.isEmpty)
        #expect(profile.prompt == nil)
    }

    @Test func theBuiltInFiveCannotBeDeleted() {
        for profile in AppProfile.defaults {
            #expect(!ProfilesModel.canDelete(id: profile.id))
        }
        #expect(ProfilesModel.canDelete(id: "new-profile"))
    }

    @Test func deletingABuiltInProfileIsRefused() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-profiles-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = ProfilesModel()
        model.store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        // An edit saved over the built-in Terminal: a delete that went through would drop it and
        // Terminal would read as its default again.
        var terse = AppProfile.terminal
        terse.prompt = "Commands only."
        model.save(terse)
        model.delete(id: "terminal")
        #expect(model.profiles.first { $0.id == "terminal" } == terse)
        // A profile the person added is deleted, so the store did take deletes.
        let added = try #require(model.add())
        model.delete(id: added)
        #expect(!model.profiles.contains { $0.id == added })
        #expect(model.error == nil)
    }

    @Test func savedEditsReplaceTheDefaultsAndAddedProfilesComeBeforeDefault() {
        var terse = AppProfile.terminal
        terse.prompt = "Commands only."
        let zed = AppProfile(
            id: "zed", name: "Zed", bundleIDs: ["dev.zed.Zed"], tone: .plain, allowsLists: false,
            rewriteLevel: .light)
        let code = AppProfile(
            id: "code", name: "Code", bundleIDs: [], tone: .plain, allowsLists: false,
            rewriteLevel: .light)
        let merged = ProfilesModel.merged(saved: [zed, terse, code])
        #expect(
            merged.map(\.id) == ["terminal", "chat", "mail", "docs", "code", "zed", "default"])
        #expect(merged.first == terse)
    }

    @Test(
        "a name becomes a lowercase hyphenated id",
        arguments: [
            ("T3 Code", "t3-code"), ("cmux", "cmux"), ("Visual Studio Code", "visual-studio-code"),
            ("Notes & Co.", "notes-co"), ("", "app"),
        ])
    func slug(name: String, expected: String) {
        #expect(ProfilesModel.slug(name) == expected)
    }

    @Test func anAddedAppReadsAsItDidUntilEdited() {
        let profile = ProfilesModel.newProfile(
            app: "com.tinyspeck.slackmacgap.beta", name: "Slack Beta", from: .chat,
            existing: AppProfile.defaults.map(\.id))
        #expect(profile.id == "slack-beta")
        #expect(profile.name == "Slack Beta")
        #expect(profile.bundleIDs == ["com.tinyspeck.slackmacgap.beta"])
        #expect(profile.tone == AppProfile.chat.tone)
        #expect(profile.rewriteLevel == AppProfile.chat.rewriteLevel)
        #expect(profile.allowsLists == AppProfile.chat.allowsLists)
    }

    @Test func onlyAnExactIDNamesTheProfileThatListsAnApp() {
        let profiles = AppProfile.defaults
        #expect(ProfilesModel.profile(listing: "com.apple.terminal", in: profiles) == .terminal)
        // Slack Beta falls under Chat by its prefix only, so it may get a profile of its own.
        #expect(ProfilesModel.profile(listing: "com.tinyspeck.beta", in: profiles) == nil)
    }

    @Test func addingAnAppSavesItsProfileOrSelectsTheOneListingIt() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-profiles-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = ProfilesModel()
        model.store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        #expect(model.add(app: "com.apple.Terminal", name: "Terminal") == "terminal")
        let id = try #require(model.add(app: "dev.zed.Zed", name: "Zed"))
        #expect(id == "zed")
        #expect(model.resolver.profile(for: "dev.zed.Zed").id == "zed")
        #expect(model.add(app: "dev.zed.Zed", name: "Zed") == "zed")
        #expect(model.profiles.filter { $0.id.hasPrefix("zed") }.count == 1)
        #expect(model.error == nil)
    }

    @Test func theResolverUsesTheEditedProfiles() {
        var terminal = AppProfile.terminal
        terminal.bundleIDs.append("dev.zed.Zed")
        let resolver = ProfilesModel.resolver(for: ProfilesModel.merged(saved: [terminal]))
        #expect(resolver.profile(for: "dev.zed.Zed") == terminal)
        #expect(resolver.profile(for: "com.apple.Terminal") == terminal)
        #expect(resolver.profile(for: "com.example.unknown") == .default)
        #expect(ProfilesModel().resolver.profile(for: "dev.zed.Zed") == .default)
    }
}
