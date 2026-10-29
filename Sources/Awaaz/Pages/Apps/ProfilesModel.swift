import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

/// The writing profiles: the built-in five as saved over their defaults, then the person's own,
/// edited on the Apps page and read by the coordinator at every take.
@Observable
final class ProfilesModel {
    /// Every profile in the order the Apps page lists them, the default last.
    private(set) var profiles: [AppProfile] = AppProfile.defaults
    /// The last store failure, shown under the editor.
    private(set) var error: String?
    /// The history store once it is open; edits are dropped with a log line before that.
    var store: TakeStore? {
        didSet { reload() }
    }

    /// The ids of the built-in profiles, which can be edited but not deleted.
    static let builtInIDs = Set(AppProfile.defaults.map(\.id))

    /// Picks the profile for an app, as the writer needs it for a take and a take's detail
    /// names it.
    var resolver: AppProfileResolver {
        Self.resolver(for: profiles)
    }

    /// A resolver over `profiles`, whose Default answers for an app none of them lists.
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

    /// Saves a changed profile over the one with the same id.
    func save(_ profile: AppProfile) {
        change { try $0.saveProfile(profile) }
    }

    /// Adds a profile named New profile with no apps and returns its id, or nil when the store
    /// is not open.
    @discardableResult func add() -> String? {
        let profile = Self.newProfile(existing: profiles.map(\.id))
        guard change({ try $0.saveProfile(profile) }) else { return nil }
        return profile.id
    }

    /// Gives an app a profile of its own and returns its id. An app a profile already lists by
    /// its exact id gets that profile's id back instead, since that profile already decides how
    /// it reads. Nil when the store is not open.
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

    /// Deletes a profile the person added; the built-in ones are refused.
    func delete(id: String) {
        guard Self.canDelete(id: id) else {
            Logger.app.error("refused to delete the built-in profile \(id, privacy: .public)")
            return
        }
        change { try $0.deleteProfile(id: id) }
    }

    /// Whether a profile may be deleted: every one but the built-in five.
    static func canDelete(id: String) -> Bool {
        !builtInIDs.contains(id)
    }

    /// The built-in profiles with any saved edits in their place, then the saved ones the
    /// person added, sorted by name, with the default last.
    static func merged(saved: [AppProfile]) -> [AppProfile] {
        let byID = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let builtIn = AppProfile.defaults.map { byID[$0.id] ?? $0 }
        let added = saved.filter { !builtInIDs.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let fallback = builtIn.filter { $0.id == AppProfile.default.id }
        return builtIn.filter { $0.id != AppProfile.default.id } + added + fallback
    }

    /// A new profile: New profile, a neutral tone, standard edits, lists allowed, no apps, with
    /// an id no profile in `existing` has.
    static func newProfile(existing: [String]) -> AppProfile {
        AppProfile(
            id: uniqueID(base: "new-profile", existing: existing), name: "New profile",
            bundleIDs: [], tone: .neutral, allowsLists: true, rewriteLevel: .standard)
    }

    /// A profile for one app, named after it and reading the way `base`, the profile the app
    /// falls under today, reads, so adding it changes nothing until it is edited. Its id is the
    /// name in lowercase with hyphens, made unique among `existing`.
    static func newProfile(
        app bundleID: String, name: String, from base: AppProfile, existing: [String]
    ) -> AppProfile {
        AppProfile(
            id: uniqueID(base: slug(name), existing: existing), name: name,
            bundleIDs: [bundleID], tone: base.tone, allowsLists: base.allowsLists,
            rewriteLevel: base.rewriteLevel, prompt: base.prompt)
    }

    /// The profile that lists `bundleID` itself rather than by a prefix, if one does.
    static func profile(listing bundleID: String, in profiles: [AppProfile]) -> AppProfile? {
        let wanted = bundleID.lowercased()
        return profiles.first { profile in
            profile.bundleIDs.contains { $0.lowercased() == wanted }
        }
    }

    /// A name as an id: lowercase letters and digits, the runs between them as one hyphen, app
    /// when nothing is left.
    static func slug(_ name: String) -> String {
        let words = name.lowercased()
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.isEmpty ? "app" : words.joined(separator: "-")
    }

    /// `base`, or `base-2`, `base-3` and on, whichever is first free in `existing`.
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
