/// Picks the profile for a bundle identifier: exact match, then the longest `.*` wildcard,
/// then the default.
public struct AppProfileResolver: Sendable, Equatable {
    private let profiles: [AppProfile]
    private let fallback: AppProfile

    /// Creates a resolver over `profiles`; `default` answers when nothing matches.
    public init(profiles: [AppProfile], default fallback: AppProfile = .default) {
        self.profiles = profiles
        self.fallback = fallback
    }

    /// The profile for `bundleID`, or the default when it is nil, empty or unknown.
    public func profile(for bundleID: String?) -> AppProfile {
        guard let bundleID, !bundleID.isEmpty else { return fallback }
        let wanted = bundleID.lowercased()
        if let exact = profiles.first(where: { profile in
            profile.bundleIDs.contains { $0.lowercased() == wanted }
        }) {
            return exact
        }
        var best: (profile: AppProfile, prefix: String)?
        for profile in profiles {
            for pattern in profile.bundleIDs where pattern.hasSuffix("*") {
                let prefix = pattern.dropLast().lowercased()
                guard wanted.hasPrefix(prefix) else { continue }
                if let current = best, current.prefix.count >= prefix.count { continue }
                best = (profile, prefix)
            }
        }
        return best?.profile ?? fallback
    }
}
