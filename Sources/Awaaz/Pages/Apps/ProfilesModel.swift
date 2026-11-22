import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

// ADR 0006 D2
@Observable
final class ProfilesModel {
    private(set) var profiles: [AppProfile] = AppProfile.defaults
    private(set) var error: String?
    var store: TakeStore? {
        didSet { reload() }
    }

    static let builtInIDs = Set(AppProfile.defaults.map(\.id))

    var resolver: AppProfileResolver {
        Self.resolver(for: profiles)
    }

    static func resolver(for profiles: [AppProfile]) -> AppProfileResolver {
        let fallback = profiles.first { $0.id == AppProfile.default.id } ?? .default
        return AppProfileResolver(
            profiles: profiles.filter { $0.id != fallback.id }, default: fallback)
    }

    func reload() {
        guard let store else {
            profiles = AppProfile.defaults
            return
        }
        do {
            profiles = Self.merged(saved: try store.profiles())
            error = nil
        } catch {
            fail(error)
        }
    }

    func save(_ profile: AppProfile) {
        change { try $0.saveProfile(profile) }
    }

    @discardableResult func add() -> String? {
        let profile = Self.newProfile(existing: profiles.map(\.id))
        guard change({ try $0.saveProfile(profile) }) else { return nil }
        return profile.id
    }

    // ADR 0006 D3
    @discardableResult func add(app bundleID: String, name: String) -> String? {
        if let owner = Self.profile(listing: bundleID, in: profiles) {
            return owner.id
        }
        let profile = Self.newProfile(
            app: bundleID, name: name, from: resolver.profile(for: bundleID),
            existing: profiles.map(\.id))
        guard change({ try $0.saveProfile(profile) }) else { return nil }
        return profile.id
    }

    func delete(id: String) {
        guard Self.canDelete(id: id) else {
            Logger.app.error("refused to delete the built-in profile \(id, privacy: .public)")
            return
        }
        change { try $0.deleteProfile(id: id) }
    }

    static func canDelete(id: String) -> Bool {
        !builtInIDs.contains(id)
    }

    static func merged(saved: [AppProfile]) -> [AppProfile] {
        let byID = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let builtIn = AppProfile.defaults.map { byID[$0.id] ?? $0 }
        let added = saved.filter { !builtInIDs.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let fallback = builtIn.filter { $0.id == AppProfile.default.id }
        return builtIn.filter { $0.id != AppProfile.default.id } + added + fallback
    }

    static func newProfile(existing: [String]) -> AppProfile {
        AppProfile(
            id: uniqueID(base: "new-profile", existing: existing), name: "New profile",
            bundleIDs: [], tone: .neutral, allowsLists: true, rewriteLevel: .standard)
    }

    // ADR 0006 D4
    static func newProfile(
        app bundleID: String, name: String, from base: AppProfile, existing: [String]
    ) -> AppProfile {
        AppProfile(
            id: uniqueID(base: slug(name), existing: existing), name: name,
            bundleIDs: [bundleID], tone: base.tone, allowsLists: base.allowsLists,
            rewriteLevel: base.rewriteLevel, prompt: base.prompt)
    }

    static func profile(listing bundleID: String, in profiles: [AppProfile]) -> AppProfile? {
        let wanted = bundleID.lowercased()
        return profiles.first { profile in
            profile.bundleIDs.contains { $0.lowercased() == wanted }
        }
    }

    static func slug(_ name: String) -> String {
        let words = name.lowercased()
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.isEmpty ? "app" : words.joined(separator: "-")
    }

    static func uniqueID(base: String, existing: [String]) -> String {
        let taken = Set(existing)
        guard taken.contains(base) else { return base }
        var number = 2
        while taken.contains("\(base)-\(number)") {
            number += 1
        }
        return "\(base)-\(number)"
    }

    @discardableResult private func change(_ edit: (TakeStore) throws -> Void) -> Bool {
        guard let store else {
            Logger.app.error("profile edit dropped: the store is not open")
            return false
        }
        do {
            try edit(store)
            profiles = Self.merged(saved: try store.profiles())
            error = nil
            return true
        } catch {
            fail(error)
            return false
        }
    }

    private func fail(_ error: any Error) {
        self.error = "Profiles could not be saved: \(error)"
        Logger.app.error("profile store failed: \(error)")
    }
}
